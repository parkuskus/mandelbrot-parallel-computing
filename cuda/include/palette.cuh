#pragma once

#include <cuda_runtime.h>

// nvcc fuses a*b+c into one FMA in device code by default (--fmad=true), which
// rounds once where the serial x86 build rounds twice. The _rn intrinsics are
// never fused, so device arithmetic rounds exactly like the serial program.
__host__ __device__ inline double mulRn(double a, double b) {
#ifdef __CUDA_ARCH__
    return __dmul_rn(a, b);
#else
    return a * b;
#endif
}

__host__ __device__ inline double addRn(double a, double b) {
#ifdef __CUDA_ARCH__
    return __dadd_rn(a, b);
#else
    return a + b;
#endif
}

__host__ __device__ inline double subRn(double a, double b) {
#ifdef __CUDA_ARCH__
    return __dsub_rn(a, b);
#else
    return a - b;
#endif
}

__host__ __device__ inline void getColorPalete(double t, unsigned char& r,
                                              unsigned char& g, unsigned char& b) {
    double r1, g1, b1, r2, g2, b2, f;
    if (t <= 0.25) {
        r1 = 242; g1 = 245; b1 = 233;
        r2 = 203; g2 = 213; b2 = 160;
        f = t / 0.25;
    } else if (t <= 0.50) {
        r1 = 203; g1 = 213; b1 = 160;
        r2 = 122; g2 = 139; b2 = 63;
        f = (t - 0.25) / 0.25;
    } else if (t <= 0.75) {
        r1 = 122; g1 = 139; b1 = 63;
        r2 = 63;  g2 = 74;  b2 = 30;
        f = (t - 0.50) / 0.25;
    } else {
        r1 = 63;  g1 = 74;  b1 = 30;
        r2 = 16;  g2 = 21;  b2 = 3;
        f = (t - 0.75) / 0.25;
    }
    r = static_cast<unsigned char>(addRn(r1, mulRn(r2 - r1, f)));
    g = static_cast<unsigned char>(addRn(g1, mulRn(g2 - g1, f)));
    b = static_cast<unsigned char>(addRn(b1, mulRn(b2 - b1, f)));
}
