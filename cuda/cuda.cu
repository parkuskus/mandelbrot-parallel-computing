#include <cuda_runtime.h>
#include <chrono>
#include <cmath>
#include <iostream>
#include <stdexcept>
#include <string>

#include "include/image.h"
#include "include/palette.cuh"
#include "include/mandelbrot.cuh"

namespace {
void checkCuda(cudaError_t error, const char* operation) {
    if (error != cudaSuccess)
        throw std::runtime_error(std::string(operation) + ": " + cudaGetErrorString(error));
}

int parseInt(const char* text) {
    size_t end = 0;
    int value = std::stoi(text, &end);
    if (text[end] != '\0') throw std::invalid_argument("invalid integer argument");
    return value;
}

double parseDouble(const char* text) {
    size_t end = 0;
    double value = std::stod(text, &end);
    if (text[end] != '\0' || !std::isfinite(value))
        throw std::invalid_argument("floating-point arguments must be finite numbers");
    return value;
}
}

void renderCuda(Image& out, int w, int h, int k,
                double cR, double cI, double vW) {
    unsigned char* deviceBuf = nullptr;
    checkCuda(cudaMalloc(reinterpret_cast<void**>(&deviceBuf), out.p.size()), "cudaMalloc");
    try {
        const dim3 block(16, 16);
        const dim3 grid((static_cast<unsigned int>(w) + block.x - 1) / block.x,
                        (static_cast<unsigned int>(h) + block.y - 1) / block.y);
        mandelbrotKernel<<<grid, block>>>(deviceBuf, w, h, k, cR, cI, vW);
        checkCuda(cudaGetLastError(), "mandelbrotKernel launch");
        checkCuda(cudaDeviceSynchronize(), "cudaDeviceSynchronize");
        checkCuda(cudaMemcpy(out.p.data(), deviceBuf, out.p.size(), cudaMemcpyDeviceToHost),
                  "cudaMemcpy device-to-host");
    } catch (...) {
        // Preserve the original error if cleanup also fails.
        cudaFree(deviceBuf);
        throw;
    }
    checkCuda(cudaFree(deviceBuf), "cudaFree");
}

int main(int argc, char* argv[]) {
    if (argc != 8) {
        std::cerr << "Usage: ./cuda <w> <h> <k> <cR> <cI> <vW> <output.jpg> > <output.txt>\n";
        return 1;
    }
    try {
        const int w = parseInt(argv[1]), h = parseInt(argv[2]), k = parseInt(argv[3]);
        const double cR = parseDouble(argv[4]), cI = parseDouble(argv[5]), vW = parseDouble(argv[6]);
        const std::string outputFile = argv[7];
        if (w <= 0 || h <= 0 || k <= 0)
            throw std::invalid_argument("w, h, and k must be > 0");
        if (cR < -2.0 || cR > 2.0 || cI < -2.0 || cI > 2.0)
            throw std::invalid_argument("cR and cI must be in [-2, 2]");
        if (vW <= 0.0 || vW > 2.25)
            throw std::invalid_argument("vW must be in (0, 2.25]");
        if (outputFile.empty()) throw std::invalid_argument("output filename must not be empty");

        int deviceCount = 0;
        checkCuda(cudaGetDeviceCount(&deviceCount), "cudaGetDeviceCount");
        if (deviceCount == 0) throw std::runtime_error("no CUDA-capable GPU is available");
        checkCuda(cudaSetDevice(0), "cudaSetDevice");
        cudaDeviceProp device{};
        checkCuda(cudaGetDeviceProperties(&device, 0), "cudaGetDeviceProperties");

        const auto t0 = std::chrono::high_resolution_clock::now();
        Image res = makeImage(w, h, 3);
        renderCuda(res, w, h, k, cR, cI, vW);
        const auto t1 = std::chrono::high_resolution_clock::now();
        saveJPG(res, outputFile);
        const auto t2 = std::chrono::high_resolution_clock::now();
        const auto processing = std::chrono::duration_cast<std::chrono::milliseconds>(t1-t0).count();
        const auto output = std::chrono::duration_cast<std::chrono::milliseconds>(t2-t1).count();

        std::cout << "================ Mandelbrot Fractal Rendering ================\n";
        std::cout << "Program Type : Parallel (CUDA)\n";
        std::cout << "GPU          : " << device.name << "\n";
        std::cout << "Block        : 16x16\n";
        std::cout << "------------------------------------------------------\n";
        std::cout << "Width        : " << w << "\n";
        std::cout << "Height       : " << h << "\n";
        std::cout << "Max Iteration: " << k << "\n";
        std::cout << "Center Real  : " << cR << "\n";
        std::cout << "Center Imag  : " << cI << "\n";
        std::cout << "View Width   : " << vW << "\n";
        std::cout << "------------------------------------------------------\n";
        std::cout << "Timing (ms)\n";
        std::cout << "  Processing : " << processing << "\n";
        std::cout << "  Output     : " << output << "\n";
        std::cout << "======================================================\n";
        return 0;
    } catch (const std::exception& error) {
        std::cerr << "Error: " << error.what() << "\n";
        return 1;
    }
}
