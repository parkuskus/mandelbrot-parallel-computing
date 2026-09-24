#include <iostream>
#include <chrono>
#include <string>
#include "include/image.h"
#include "include/palette.h"
#include "include/mandelbrot.h"

using namespace std;

Image mandelbrotOMP(int w, int h, int k, double cR, double cI, double vW) {
    Image out = makeImage(w, h, 3);
    unsigned char* buf = out.p.data();

    for (int y = 0; y < h; ++y)
        computeRow(y, w, h, k, cR, cI, vW, buf);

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

    int usedThreads = 1;

    auto t0 = chrono::high_resolution_clock::now();
    Image res = mandelbrotOMP(w, h, k, cR, cI, vW);
    auto t1 = chrono::high_resolution_clock::now();
    saveJPG(res, outputFile);
    auto t2 = chrono::high_resolution_clock::now();

    auto tProc   = chrono::duration_cast<chrono::milliseconds>(t1 - t0).count();
    auto tOutput = chrono::duration_cast<chrono::milliseconds>(t2 - t1).count();

    cout << "================ Mandelbrot Fractal Rendering ================\n";
    cout << "Program Type : Parallel (OpenMP)\n";
    cout << "Threads      : " << usedThreads << "\n";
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
