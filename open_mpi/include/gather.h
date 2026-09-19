#pragma once

#include <mpi.h>
#include <vector>
#include "distribute.h" // getRowRange()

// Tabel byte-offset Gatherv: recvcounts[r] = count_r*w*3, displs[r] = start_r*w*3.
struct GatherPlan {
    std::vector<int> recvcounts;
    std::vector<int> displs;
};

// Bangun tabel Gatherv dari getRowRange(); dipanggil semua rank.
inline GatherPlan buildGatherPlan(int h, int size, int w) {
    GatherPlan plan;
    plan.recvcounts.resize(static_cast<size_t>(size));
    plan.displs.resize(static_cast<size_t>(size));

    for (int r = 0; r < size; ++r) {
        RowRange rr = getRowRange(h, r, size);
        int count = rr.end - rr.start; // bisa 0 jika h < size
        plan.recvcounts[static_cast<size_t>(r)] = count * w * 3;
        plan.displs[static_cast<size_t>(r)]     = rr.start * w * 3;
    }
    return plan;
}

// Kumpulkan potongan lokal ke fullBuf rank 0 via MPI_Gatherv.
inline void gatherImage(const unsigned char* localBuf, int localCount,
                        unsigned char* fullBuf, const GatherPlan& plan) {
    MPI_Gatherv(const_cast<unsigned char*>(localBuf), localCount, MPI_UNSIGNED_CHAR,
                fullBuf,
                plan.recvcounts.data(), plan.displs.data(),
                MPI_UNSIGNED_CHAR, 0, MPI_COMM_WORLD);
}

// MAX waktu Processing antar rank; hanya valid di rank 0.
inline long reduceMaxProcessing(long localMs) {
    long maxMs = 0;
    MPI_Reduce(&localMs, &maxMs, 1, MPI_LONG, MPI_MAX, 0, MPI_COMM_WORLD);
    return maxMs;
}
