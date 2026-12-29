#ifndef RUNNER_CUTOUT_H_
#define RUNNER_CUTOUT_H_

#include <windows.h>

#include <cstdint>
#include <string>
#include <vector>

// Finds what is in front in a picture, with a model that Windows runs itself
// (Windows ML). Beside lock.h in the library that is built with exceptions.

// The side of the picture the model looks at, and of its answer.
constexpr uint32_t kCutoutSide = 1024;

// Whether this Windows can: 10 from May 2020 (2004) on.
bool CutoutIsThere();

// |pixels| are four bytes each, red, green, blue and one that doesn't count.
// How sure the model is comes to |window| as |message| with |id| and a
// std::vector<uint8_t>* that is the receiver's to delete: a byte a pixel, or
// none when it didn't work.
void CutOut(HWND window, UINT message, WPARAM id, std::wstring model,
            std::vector<uint8_t> pixels);

// The same, and waits for it.
std::vector<uint8_t> CutOutNow(const std::wstring& model,
                               const std::vector<uint8_t>& pixels);

#endif  // RUNNER_CUTOUT_H_
