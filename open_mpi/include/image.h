#pragma once
// S1 Aufar (FROZEN): wadah gambar BGR + I/O JPG. Disalin dari serial.cpp.
// Pemilik file ini: S1. S2-S4 hanya memakai, dilarang mengubah.

#include <vector>
#include <string>
#include <opencv2/opencv.hpp>

struct Image {
    int w, h, c;
    std::vector<unsigned char> p;
    unsigned char* at(int x, int y) { return &p[(y * w + x) * c]; }
    const unsigned char* at(int x, int y) const { return &p[(y * w + x) * c]; }
    unsigned char& at(int x, int y, int ch) { return at(x, y)[ch]; }
    const unsigned char& at(int x, int y, int ch) const { return at(x, y)[ch]; }
};

inline Image makeImage(int w, int h, int c, unsigned char fill = 0) {
    return Image{w, h, c, std::vector<unsigned char>(
        static_cast<size_t>(w) * static_cast<size_t>(h) * static_cast<size_t>(c), fill)};
}

// Sama di serial maupun paralel: tidak diparalelkan, hanya rank 0 yang memanggil.
inline void saveJPG(const Image &img, const std::string &f) {
    cv::Mat mat(img.h, img.w, CV_8UC3, const_cast<unsigned char*>(img.p.data()));
    cv::imwrite(f, mat);
}
