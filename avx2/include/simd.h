#pragma once

#include <algorithm>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <immintrin.h>

#include "palette.h"

// All four pixels x..x+3 must lie in the same row and within the image.
inline void computeFourPixels(int x, int y, int w, int h, int k,
                              double cR, double cI, double vW,
                              unsigned char* fullBuf) {
    const double vH = vW * static_cast<double>(h) / static_cast<double>(w);
    const double ci = cI + vW / 2.0 + ((y + 0.5) / h) * vH;
    double cr[4];
    std::int64_t iterations[4] = {};

    for (int lane = 0; lane < 4; ++lane) {
        cr[lane] = cR - vW / 2.0 + ((x + lane + 0.5) / w) * vW;
        const double q = (cr[lane] - 0.25) * (cr[lane] - 0.25) + (ci * ci);
        if (q * (q + (cr[lane] - 0.25)) <= 0.25 * (ci * ci)) {
            iterations[lane] = k;
        } else if ((cr[lane] + 1.0) * (cr[lane] + 1.0) + (ci * ci) <= 0.0625) {
            iterations[lane] = k;
        }
    }

    const __m256d real = _mm256_loadu_pd(cr);
    const __m256d imag = _mm256_set1_pd(ci);
    const __m256d four = _mm256_set1_pd(4.0);
    const __m256d two = _mm256_set1_pd(2.0);
    const __m256i limit = _mm256_set1_epi64x(k);
    const __m256i one = _mm256_set1_epi64x(1);
    __m256i counts = _mm256_loadu_si256(reinterpret_cast<const __m256i*>(iterations));
    __m256d zr = _mm256_setzero_pd();
    __m256d zi = _mm256_setzero_pd();

    for (;;) {
        const __m256d zrSquared = _mm256_mul_pd(zr, zr);
        const __m256d ziSquared = _mm256_mul_pd(zi, zi);
        const __m256d withinRadius =
            _mm256_cmp_pd(_mm256_add_pd(zrSquared, ziSquared), four, _CMP_LE_OQ);
        const __m256d active = _mm256_and_pd(
            withinRadius, _mm256_castsi256_pd(_mm256_cmpgt_epi64(limit, counts)));
        if (_mm256_movemask_pd(active) == 0) {
            break;
        }

        const __m256d newZr = _mm256_add_pd(_mm256_sub_pd(zrSquared, ziSquared), real);
        const __m256d newZi = _mm256_add_pd(
            _mm256_mul_pd(_mm256_mul_pd(two, zr), zi), imag);
        zr = _mm256_blendv_pd(zr, newZr, active);
        zi = _mm256_blendv_pd(zi, newZi, active);
        counts = _mm256_add_epi64(counts,
                                  _mm256_and_si256(_mm256_castpd_si256(active), one));
    }

    double finalZr[4], finalZi[4];
    _mm256_storeu_pd(finalZr, zr);
    _mm256_storeu_pd(finalZi, zi);
    _mm256_storeu_si256(reinterpret_cast<__m256i*>(iterations), counts);

    for (int lane = 0; lane < 4; ++lane) {
        unsigned char r = 0, g = 0, b = 0;
        if (iterations[lane] < k) {
            const double absZ = std::sqrt(finalZr[lane] * finalZr[lane] +
                                          finalZi[lane] * finalZi[lane]);
            const double s = static_cast<double>(iterations[lane]) -
                             std::log2(std::log(absZ)) + 4.0;
            double t = std::pow(std::log(1.0 + s) / std::log(1.0 + k), 0.5);
            t = std::min(1.0, std::max(0.0, t));
            getColorPalete(t, r, g, b);
        }

        const std::size_t index =
            (static_cast<std::size_t>(y) * static_cast<std::size_t>(w) +
             static_cast<std::size_t>(x + lane)) * 3;
        fullBuf[index + 2] = r;
        fullBuf[index + 1] = g;
        fullBuf[index] = b;
    }
}
