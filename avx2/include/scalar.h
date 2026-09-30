#pragma once

#include <algorithm>
#include <cmath>
#include <cstddef>

#include "palette.h"

// Scalar reference for one pixel. The final AVX2 implementation also uses it
// for the remaining one to three pixels when the width is not divisible by 4.
inline void computePixelScalar(int x, int y, int w, int h, int k,
                               double cR, double cI, double vW,
                               unsigned char* fullBuf) {
    const double vH = vW * static_cast<double>(h) / static_cast<double>(w);
    const double cr = cR - vW / 2.0 + ((x + 0.5) / w) * vW;
    const double ci = cI + vW / 2.0 + ((y + 0.5) / h) * vH;

    int n = 0;
    double zr = 0.0;
    double zi = 0.0;
    const double q = (cr - 0.25) * (cr - 0.25) + (ci * ci);

    if (q * (q + (cr - 0.25)) <= 0.25 * (ci * ci)) {
        n = k;
    } else if ((cr + 1.0) * (cr + 1.0) + (ci * ci) <= 0.0625) {
        n = k;
    }

    while (zr * zr + zi * zi <= 4.0 && n < k) {
        const double temp = zr * zr - zi * zi + cr;
        zi = 2.0 * zr * zi + ci;
        zr = temp;
        ++n;
    }

    unsigned char r = 0;
    unsigned char g = 0;
    unsigned char b = 0;

    if (n < k) {
        const double absZ = std::sqrt(zr * zr + zi * zi);
        const double s = static_cast<double>(n) -
                         std::log2(std::log(absZ)) + 4.0;
        double t = std::pow(std::log(1.0 + s) / std::log(1.0 + k), 0.5);
        t = std::min(1.0, std::max(0.0, t));
        getColorPalete(t, r, g, b);
    }

    const std::size_t index =
        (static_cast<std::size_t>(y) * static_cast<std::size_t>(w) +
         static_cast<std::size_t>(x)) * 3;
    fullBuf[index + 2] = r;
    fullBuf[index + 1] = g;
    fullBuf[index] = b;
}
