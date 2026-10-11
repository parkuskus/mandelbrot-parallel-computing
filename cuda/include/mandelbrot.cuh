#pragma once

#include <cstddef>
#include <cmath>
#include <cuda_runtime.h>
#include "palette.cuh"

__device__ inline void computePixelCuda(unsigned char* out, int x, int y,
                                        int w, int h, int k,
                                        double cR, double cI, double vW) {
    // Every product that feeds an add/sub uses mulRn/addRn/subRn (palette.cuh)
    // so nvcc cannot fuse it into an FMA; evaluation order matches serial.
    double vH = vW * (double)h / (double)w;
    double cr = addRn(cR - vW / 2.0, mulRn((x + 0.5) / w, vW));
    double ci = addRn(cI + vH / 2.0, mulRn((y + 0.5) / h, vH));
    int n = 0;
    double zr = 0.0, zi = 0.0;
    double q = addRn(mulRn(cr - 0.25, cr - 0.25), mulRn(ci, ci));
    if (mulRn(q, q + (cr - 0.25)) <= mulRn(0.25, mulRn(ci, ci))) {
        n = k;
    } else if (addRn(mulRn(cr + 1.0, cr + 1.0), mulRn(ci, ci)) <= 0.0625) {
        n = k;
    }
    while (addRn(mulRn(zr, zr), mulRn(zi, zi)) <= 4.0 && n < k) {
        double temp = addRn(subRn(mulRn(zr, zr), mulRn(zi, zi)), cr);
        zi = addRn(mulRn(mulRn(2.0, zr), zi), ci);
        zr = temp;
        ++n;
    }
    unsigned char r = 0, g = 0, b = 0;
    if (n < k) {
        double abs_z = std::sqrt(addRn(mulRn(zr, zr), mulRn(zi, zi)));
        double s = (double)n - std::log2(std::log(abs_z)) + 4.0;
        double t = std::pow(std::log(1.0 + s) / std::log(1.0 + k), 0.5);
        // Equivalent to serial's min(1, max(0, t)), including its NaN behavior.
        t = t > 0.0 ? t : 0.0;
        t = t < 1.0 ? t : 1.0;
        getColorPalete(t, r, g, b);
    }
    const size_t index = (static_cast<size_t>(y) * w + x) * 3;
    out[index + 2] = r;
    out[index + 1] = g;
    out[index] = b;
}

// Each CUDA thread computes one pixel in the image buffer.
__global__ void mandelbrotKernel(unsigned char* out, int w, int h, int k,
                                 double cR, double cI, double vW) {
    const size_t x = static_cast<size_t>(blockIdx.x) * blockDim.x + threadIdx.x;
    const size_t y = static_cast<size_t>(blockIdx.y) * blockDim.y + threadIdx.y;
    if (x >= static_cast<size_t>(w) || y >= static_cast<size_t>(h)) return;
    computePixelCuda(out, static_cast<int>(x), static_cast<int>(y),
                     w, h, k, cR, cI, vW);
}
