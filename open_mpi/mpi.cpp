// S1 Aufar: skeleton main. Jalan serial (size==1), siap disisipi MPI di S2/S3.
// S2 Jason: MPI_Init/Rank/Size + getRowRange + localBuf per rank (blok // S2:).
// S3 Bryan: tambah Gatherv + Reduce + saveJPG rank-0 di blok // S3: di bawah.

#include <mpi.h>
#include <iostream>
#include <chrono>
#include <string>
#include <vector>
#include <algorithm>
#include "image.h"
#include "palette.h"
#include "mandelbrot.h"
#include "distribute.h"
#include "gather.h"

int main(int argc, char *argv[])
{
    // S1: parsing + validasi (sama persis dengan serial)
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

    // S1: timing skeleton. S3 akan tambah Barrier sebelum t0
    // dan Reduce MAX untuk tProc (termasuk Gatherv).
    auto t0 = std::chrono::high_resolution_clock::now();
    computeRows(startRow, endRow, w, h, k, cR, cI, vW, localBuf.data());
    auto t1 = std::chrono::high_resolution_clock::now();

    Image res = makeImage(w, h, 3);
    std::copy(localBuf.begin(), localBuf.end(), res.p.begin());
    saveJPG(res, outputFile);
    auto t2 = std::chrono::high_resolution_clock::now();

    auto tProc = std::chrono::duration_cast<std::chrono::milliseconds>(t1 - t0).count();
    auto tOutput = std::chrono::duration_cast<std::chrono::milliseconds>(t2 - t1).count();

    // S3: hanya rank 0 yang print. Rank lain dilarang print/tulis file.
    std::cout << "\n";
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
    std::cout << "  Processing : " << tProc << "\n";
    std::cout << "  Output     : " << tOutput << "\n";
    std::cout << "==============================================================\n";
    std::cout << "\n";

    MPI_Finalize();
    return 0;
}
