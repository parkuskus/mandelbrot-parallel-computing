#include <chrono>
#include <iostream>
#include <string>

#include "include/image.h"
#include "include/palette.h"
#include "include/scalar.h"

namespace {

bool cpuSupportsAVX2() {
#if (defined(__GNUC__) || defined(__clang__)) && \
    (defined(__i386__) || defined(__x86_64__))
    __builtin_cpu_init();
    return __builtin_cpu_supports("avx2");
#else
    return false;
#endif
}

Image mandelbrotAVX2(int w, int h, int k, double cR, double cI, double vW) {
    Image out = makeImage(w, h, 3);
    unsigned char* buffer = out.p.data();
    const int groupedWidth = (w / 4) * 4;

    for (int y = 0; y < h; ++y) {
        // S1 reference path. S2 replaces only these four calls with one
        // computeFourPixels(x, ...) call from include/simd.h.
        for (int x = 0; x < groupedWidth; x += 4) {
            computePixelScalar(x, y, w, h, k, cR, cI, vW, buffer);
            computePixelScalar(x + 1, y, w, h, k, cR, cI, vW, buffer);
            computePixelScalar(x + 2, y, w, h, k, cR, cI, vW, buffer);
            computePixelScalar(x + 3, y, w, h, k, cR, cI, vW, buffer);
        }

        // Keep the final one to three pixels on the scalar reference path.
        for (int x = groupedWidth; x < w; ++x) {
            computePixelScalar(x, y, w, h, k, cR, cI, vW, buffer);
        }
    }

    return out;
}

}  // namespace

int main(int argc, char* argv[]) {
    if (argc < 8) {
        std::cerr
            << "Usage: ./avx2 <w> <h> <k> <cR> <cI> <vW> <output.jpg> "
               "> <output.txt>\n";
        return 1;
    }

    const int w = std::stoi(argv[1]);
    const int h = std::stoi(argv[2]);
    const int k = std::stoi(argv[3]);
    const double cR = std::stod(argv[4]);
    const double cI = std::stod(argv[5]);
    const double vW = std::stod(argv[6]);
    const std::string outputFile = argv[7];

    if (w <= 0 || h <= 0 || k <= 0 || vW <= 0.0) {
        std::cerr << "Error: w, h, k, vW must be > 0\n";
        return 1;
    }

    if (!cpuSupportsAVX2()) {
        std::cerr << "Error: this CPU does not support AVX2\n";
        return 1;
    }

    const auto t0 = std::chrono::high_resolution_clock::now();
    Image result = mandelbrotAVX2(w, h, k, cR, cI, vW);
    const auto t1 = std::chrono::high_resolution_clock::now();
    saveJPG(result, outputFile);
    const auto t2 = std::chrono::high_resolution_clock::now();

    const auto processing =
        std::chrono::duration_cast<std::chrono::milliseconds>(t1 - t0).count();
    const auto output =
        std::chrono::duration_cast<std::chrono::milliseconds>(t2 - t1).count();

    std::cout << "================ Mandelbrot Fractal Rendering ================\n";
    std::cout << "Program Type : Parallel (AVX2)\n";
    std::cout << "------------------------------------------------------\n";
    std::cout << "Width        : " << w << '\n';
    std::cout << "Height       : " << h << '\n';
    std::cout << "Max Iteration: " << k << '\n';
    std::cout << "Center Real  : " << cR << '\n';
    std::cout << "Center Imag  : " << cI << '\n';
    std::cout << "View Width   : " << vW << '\n';
    std::cout << "------------------------------------------------------\n";
    std::cout << "Timing (ms)\n";
    std::cout << "  Processing : " << processing << '\n';
    std::cout << "  Output     : " << output << '\n';
    std::cout << "======================================================\n";

    return 0;
}
