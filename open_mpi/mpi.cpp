#include <mpi.h>
#include <iostream>
#include <chrono>
#include <string>
#include <vector>
#include <algorithm> // dipertahankan untuk kompatibilitas
#include <climits>   // INT_MAX untuk guard overflow recvcounts/displs
#include "image.h"
#include "palette.h"
#include "mandelbrot.h"
#include "distribute.h"
#include "gather.h"

int main(int argc, char *argv[])
{
    // Parsing + validasi (sama persis dengan serial)
    if (argc < 8)
    {
        std::cerr << "Usage: ./mpi <w> <h> <k> <cR> <cI> <vW> <output.jpg> > <output.txt>\n";
        return 1;
    }

    int w = std::stoi(argv[1]);
    int h = std::stoi(argv[2]);
    int k = std::stoi(argv[3]);
    double cR = std::stod(argv[4]);
    double cI = std::stod(argv[5]);
    double vW = std::stod(argv[6]);
    std::string outputFile = argv[7];

    if (w <= 0 || h <= 0 || k <= 0 || vW <= 0.0)
    {
        std::cerr << "Error: w, h, k, vW must be > 0\n";
        return 1;
    }

    // MPI_Init + Rank/Size + getRowRange().
    MPI_Init(&argc, &argv);
    int rank = 0, size = 1;
    MPI_Comm_rank(MPI_COMM_WORLD, &rank);
    MPI_Comm_size(MPI_COMM_WORLD, &size);

    RowRange range = getRowRange(h, rank, size);
    int startRow = range.start;
    int endRow   = range.end;
    int count    = endRow - startRow;

    // Local buffer per rank dalam heap, diisii via computeRows() untuk dikirim ke rank 0 saat Gatherv
    std::vector<unsigned char> localBuf(static_cast<size_t>(count) * w * 3);

    // Finalisasi assembly. Jangan ubah blok di atas.
    // Alur waktu:
    //   Barrier -> t0 -> computeRows -> Gatherv -> t1 (Processing = MAX via Reduce)
    //   -> saveJPG rank 0 -> t2 (Output). Gatherv TERMASUK dalam Processing.

    // ---- Rencana gather (sama di semua rank) ----
    // recvcounts[r] = count_r*w*3 byte, displs[r] = start_r*w*3 byte.
    GatherPlan plan = buildGatherPlan(h, size, w);

    // Guard overflow int MPI: citra terbesar tucil 8192x8192x3 ~= 201 MB,
    // jauh di bawah INT_MAX. Jika suatu saat melebihi, abort kolektif
    // daripada menghasilkan gambar korup diam-diam.
    {
        long long totalBytes = static_cast<long long>(h) * w * 3LL;
        if (totalBytes > static_cast<long long>(INT_MAX)) {
            if (rank == 0) {
                std::cerr << "Error: image too large for MPI int counts\n";
            }
            MPI_Abort(MPI_COMM_WORLD, 1);
        }
    }

    // ---- Buffer penuh hanya di rank 0 (hemat memori rank lain) ----
    // Rank non-0 tetap butuh localBuf tapi tidak butuh fullBuf.
    // Alokasi h*w*3 byte hanya di rank 0.
    std::vector<unsigned char> fullBuf;
    if (rank == 0) {
        fullBuf.resize(static_cast<size_t>(h) * static_cast<size_t>(w) * 3u);
    }

    // ---- Barrier agar t0 adil antar rank ----
    // Tanpa barrier, rank yang start lebih dulu terlihat lebih lambat dan
    // speedup tidak valid. Semua rank wajib tiba di sini sebelum timer jalan.
    MPI_Barrier(MPI_COMM_WORLD);
    auto t0 = std::chrono::high_resolution_clock::now();

    // ---- Komputasi lokal ----
    // computeRows() verbatim serial; hanya baris [startRow, endRow) milik rank ini.
    // Aman saat count==0 (h < size): loop langsung selesai, data() boleh kosong.
    computeRows(startRow, endRow, w, h, k, cR, cI, vW, localBuf.data());

    // ---- Kumpulkan ke rank 0 (BIAYA NYATA, masuk Processing) ----
    // MPI_Gatherv menangani potongan tak merata (h % size != 0).
    // localCount = count*w*3 byte milik rank ini.
    gatherImage(localBuf.data(), count * w * 3,
                rank == 0 ? fullBuf.data() : nullptr, plan);

    auto t1 = std::chrono::high_resolution_clock::now();
    long localMs =
        std::chrono::duration_cast<std::chrono::milliseconds>(t1 - t0).count();

    // ---- MAX antar rank -> hanya rank 0 yang valid ----
    // Rank lain menerima dummy dan DILARANG print/memakai nilainya.
    // Catatan: Reduce sendiri di luar t0-t1; yang wajib di dalam adalah Gatherv.
    long procMs = reduceMaxProcessing(localMs);

    // ---- Rank 0 saja: saveJPG + print. Rank lain langsung finalize ----
    long outMs = 0;
    if (rank == 0) {
        auto tSave0 = std::chrono::high_resolution_clock::now();

        // Pindahkan buffer ke Image tanpa copy ulang (hemat 201 MB untuk 8K).
        // Layout fullBuf identik serial: baris 0..h-1 contiguous, BGR per piksel.
        Image res;
        res.w = w;
        res.h = h;
        res.c = 3;
        res.p = std::move(fullBuf);
        saveJPG(res, outputFile);

        auto t2 = std::chrono::high_resolution_clock::now();
        outMs =
            std::chrono::duration_cast<std::chrono::milliseconds>(t2 - tSave0).count();

        // Format stdout persis serial, hanya beda tipe.
        // Tidak ada "\n" ekstra di awal/akhir agar diff output.txt bersih.
        std::cout << "================ Mandelbrot Fractal Rendering ================\n";
        std::cout << "Program Type : Parallel (MPI)\n";
        std::cout << "------------------------------------------------------\n";
        std::cout << "Width        : " << w << "\n";
        std::cout << "Height       : " << h << "\n";
        std::cout << "Max Iteration: " << k << "\n";
        std::cout << "Center Real  : " << cR << "\n";
        std::cout << "Center Imag  : " << cI << "\n";
        std::cout << "View Width   : " << vW << "\n";
        std::cout << "------------------------------------------------------\n";
        std::cout << "Timing (ms)\n";
        std::cout << "  Processing : " << procMs << "\n";
        std::cout << "  Output     : " << outMs << "\n";
        std::cout << "======================================================\n";
    }

    // ---- Finalisasi kolektif (semua rank wajib sampai sini) ----
    MPI_Finalize();
    return 0;
}
