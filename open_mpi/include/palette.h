#pragma once

inline void getColorPalete(double t, unsigned char& r, unsigned char& g, unsigned char& b) {
    if (t <= 0.15) {
        double ratio = t / 0.15;
        r = 255;
        g = static_cast<unsigned char>(255.0 * (1.0 - 0.20 * ratio));
        b = static_cast<unsigned char>(255.0 * (1.0 - ratio));
    } else if (t <= 0.33) {
        double ratio = (t - 0.15) / 0.18;
        r = static_cast<unsigned char>(255.0 * (1.0 - 0.47 * ratio));
        g = static_cast<unsigned char>(255.0 * (0.80 - 0.68 * ratio));
        b = static_cast<unsigned char>(255.0 * (0.75 * ratio));
    } else if (t <= 0.67) {
        double ratio = (t - 0.33) / 0.34;
        r = static_cast<unsigned char>(255.0 * 0.53 * (1.0 - ratio));
        g = static_cast<unsigned char>(255.0 * 0.12 * (1.0 - ratio));
        b = static_cast<unsigned char>(255.0 * (0.75 - 0.15 * ratio));
    } else if (t <= 0.85) {
        double ratio = (t - 0.67) / 0.18;
        r = 0;
        g = static_cast<unsigned char>(255.0 * 0.40 * ratio);
        b = static_cast<unsigned char>(255.0 * (0.60 + 0.40 * ratio));
    } else {
        double ratio = (t - 0.85) / 0.15;
        r = static_cast<unsigned char>(255.0 * ratio);
        g = static_cast<unsigned char>(255.0 * (0.40 + 0.60 * ratio));
        b = 255;
    }
}
