#pragma once
// The "Girl" filter: a softer, more feminine face, drawn from the 106 face points.
//   shape   slimmer jaw and chin, bigger eyes, narrower nose, fuller lips, higher brows
//   skin    smoother skin, less beard shadow, a light glow
//   makeup  eyeliner, eyeshadow, blush, lipstick
// Only a box around the face is worked on, so 1080p costs no more than 720p.

#include "facetracker.h"
#include "image.h"

#include <array>

struct Look {
    float shape = 0.7f, skin = 0.7f, makeup = 0.7f;
    std::array<uint8_t, 3> lipstick{60, 40, 190}; // B, G, R
    std::array<uint8_t, 3> blush{150, 120, 235};
    std::array<uint8_t, 3> shadow{110, 80, 120};
};

// Draws the filter into `frame` (BGRA) in place.
void applyGirl(const View &frame, const FacePoints &points, const Look &look);
