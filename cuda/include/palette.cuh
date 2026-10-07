#pragma once

#include <cuda_runtime.h>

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
    r = static_cast<unsigned char>(r1 + (r2 - r1) * f);
    g = static_cast<unsigned char>(g1 + (g2 - g1) * f);
    b = static_cast<unsigned char>(b1 + (b2 - b1) * f);
}
