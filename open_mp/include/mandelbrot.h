#pragma once

#include <cmath>
#include <algorithm>
#include "palette.h"

inline void computeRow(int y, int w, int h, int k,
                       double cR, double cI, double vW, unsigned char* fullBuf) {
    double vH = vW * (double)h / (double)w;

    for (int x = 0; x < w; ++x) {
        double cr = cR - vW / 2.0 + ((x + 0.5) / w) * vW;
        double ci = cI + vH / 2.0 + ((y + 0.5) / h) * vH;

        int n = 0;
        double zr = 0.0;
        double zi = 0.0;
        double q = (cr - 0.25) * (cr - 0.25) + (ci * ci);
        if (q * (q + (cr - 0.25)) <= 0.25 * (ci * ci)) {
            n = k;
        } else if ((cr + 1.0) * (cr + 1.0) + (ci * ci) <= 0.0625) {
            n = k;
        }

        while (zr*zr + zi*zi <= 4.0 && n < k) {
            double temp = zr*zr - zi*zi + cr;
            zi = 2.0 * zr * zi + ci;
            zr = temp;
            n++;
        }
        unsigned char r = 0, g = 0, b = 0;

        if (n < k) {
            double abs_z = std::sqrt(zr * zr + zi * zi);
            double s = (double)n - std::log2(std::log(abs_z)) + 4.0;
            double t = std::pow(std::log(1.0 + s) / std::log(1.0 + k), 0.5);

            t = std::min(1.0, std::max(0.0, t));

            getColorPalete(t, r, g, b);
        }

        size_t idx = (static_cast<size_t>(y) * w + x) * 3;
        fullBuf[idx + 2] = r;
        fullBuf[idx + 1] = g;
        fullBuf[idx + 0] = b;
    }
}
