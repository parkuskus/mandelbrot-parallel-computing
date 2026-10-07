#pragma once

#include <cstddef>
#include <limits>
#include <stdexcept>
#include <string>
#include <vector>
#include <opencv2/core.hpp>
#include <opencv2/imgcodecs.hpp>

struct Image {
    int w, h, c;
    std::vector<unsigned char> p;
    unsigned char* at(int x, int y) {
        return &p[(static_cast<size_t>(y) * w + x) * c];
    }
    const unsigned char* at(int x, int y) const {
        return &p[(static_cast<size_t>(y) * w + x) * c];
    }
    unsigned char& at(int x, int y, int ch) { return at(x, y)[ch]; }
    const unsigned char& at(int x, int y, int ch) const { return at(x, y)[ch]; }
};

inline Image makeImage(int w, int h, int c, unsigned char fill = 0) {
    if (w <= 0 || h <= 0 || c <= 0)
        throw std::invalid_argument("image dimensions must be > 0");
    const size_t max = std::numeric_limits<size_t>::max();
    if (static_cast<size_t>(w) > max / static_cast<size_t>(h) ||
        static_cast<size_t>(w) * h > max / static_cast<size_t>(c))
        throw std::overflow_error("image buffer size overflow");
    return Image{w, h, c, std::vector<unsigned char>(
        static_cast<size_t>(w) * h * c, fill)};
}

// OpenCV stays on the host; the buffer is stored in BGR channel order.
inline void saveJPG(const Image& img, const std::string& file) {
    cv::Mat mat(img.h, img.w, CV_8UC3, const_cast<unsigned char*>(img.p.data()));
    if (!cv::imwrite(file, mat))
        throw std::runtime_error("could not write output image: " + file);
}
