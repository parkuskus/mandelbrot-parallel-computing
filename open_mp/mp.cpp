#include <iostream>
#include <chrono>
#include <string>
#include <cstdlib>
#ifdef _OPENMP
#include <omp.h>
#endif
#include "include/image.h"
#include "include/palette.h"
#include "include/mandelbrot.h"

using namespace std;

namespace {
int gUsedThreads = 1;
}

Image mandelbrotOMP(int w, int h, int k, double cR, double cI, double vW) {
    Image out = makeImage(w, h, 3);
    unsigned char* buf = out.p.data();
    int threadsInRegion = 1;

#ifdef _OPENMP
    // Keep schedule(runtime) controllable from OMP_SCHEDULE; when the variable
    // is absent, use the fastest measured abyss schedule from the S2 matrix.
    if (std::getenv("OMP_SCHEDULE") == nullptr) {
        omp_set_schedule(omp_sched_static, 1);
    }

#pragma omp parallel default(none) shared(buf, w, h, k, cR, cI, vW, threadsInRegion)
    {
#pragma omp single
        {
            threadsInRegion = omp_get_num_threads();
        }

        // Each thread owns complete rows, so every write goes to a disjoint slice
        // of the image buffer. schedule(runtime) lets OMP_SCHEDULE drive tests.
#pragma omp for schedule(runtime)
        for (int y = 0; y < h; ++y)
            computeRow(y, w, h, k, cR, cI, vW, buf);
    }
#else
    for (int y = 0; y < h; ++y)
        computeRow(y, w, h, k, cR, cI, vW, buf);
#endif

    gUsedThreads = threadsInRegion;
    return out;
}

int main(int argc, char *argv[]) {
    if (argc < 8) {
        cerr << "Usage: ./mp <w> <h> <k> <cR> <cI> <vW> <output.jpg> > <output.txt>\n";
        return 1;
    }

    int w = stoi(argv[1]);
    int h = stoi(argv[2]);
    int k = stoi(argv[3]);
    double cR = stod(argv[4]);
    double cI = stod(argv[5]);
    double vW = stod(argv[6]);
    string outputFile = argv[7];

    if (w <= 0 || h <= 0 || k <= 0 || vW <= 0.0) {
        cerr << "Error: w, h, k, vW must be > 0\n";
        return 1;
    }

    auto t0 = chrono::high_resolution_clock::now();
    Image res = mandelbrotOMP(w, h, k, cR, cI, vW);
    auto t1 = chrono::high_resolution_clock::now();
    saveJPG(res, outputFile);
    auto t2 = chrono::high_resolution_clock::now();

    auto tProc   = chrono::duration_cast<chrono::milliseconds>(t1 - t0).count();
    auto tOutput = chrono::duration_cast<chrono::milliseconds>(t2 - t1).count();

    cout << "================ Mandelbrot Fractal Rendering ================\n";
    cout << "Program Type : Parallel (OpenMP)\n";
    cout << "Threads      : " << gUsedThreads << "\n";
    cout << "------------------------------------------------------\n";
    cout << "Width        : " << w << "\n";
    cout << "Height       : " << h << "\n";
    cout << "Max Iteration: " << k << "\n";
    cout << "Center Real  : " << cR << "\n";
    cout << "Center Imag  : " << cI << "\n";
    cout << "View Width   : " << vW << "\n";
    cout << "------------------------------------------------------\n";
    cout << "Timing (ms)\n";
    cout << "  Processing : " << tProc   << "\n";
    cout << "  Output     : " << tOutput << "\n";
    cout << "======================================================\n";

    return 0;
}
