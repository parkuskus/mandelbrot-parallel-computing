#pragma once

#include <cstddef>
#include <string>
#include <vector>

#include <opencv2/core.hpp>
#include <opencv2/imgcodecs.hpp>

struct Image {
    int w, h, c;
    std::vector<unsigned char> p;

    unsigned char* at(int x, int y) {
        const std::size_t index =
            (static_cast<std::size_t>(y) * static_cast<std::size_t>(w) +
             static_cast<std::size_t>(x)) * static_cast<std::size_t>(c);
        return &p[index];
    }

    const unsigned char* at(int x, int y) const {
        const std::size_t index =
            (static_cast<std::size_t>(y) * static_cast<std::size_t>(w) +
             static_cast<std::size_t>(x)) * static_cast<std::size_t>(c);
        return &p[index];
    }

    unsigned char& at(int x, int y, int channel) {
        return at(x, y)[channel];
    }

    const unsigned char& at(int x, int y, int channel) const {
        return at(x, y)[channel];
    }
};

inline Image makeImage(int w, int h, int c, unsigned char fill = 0) {
    const std::size_t size =
        static_cast<std::size_t>(w) * static_cast<std::size_t>(h) *
        static_cast<std::size_t>(c);
    return Image{w, h, c, std::vector<unsigned char>(size, fill)};
}

inline void saveJPG(const Image& image, const std::string& filename) {
    cv::Mat mat(image.h, image.w, CV_8UC3,
                const_cast<unsigned char*>(image.p.data()));
    cv::imwrite(filename, mat);
}
