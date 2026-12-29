#ifndef RUNNER_VIDEO_H_
#define RUNNER_VIDEO_H_

#include <windows.h>

#include <cstdint>
#include <string>

// Makes a video small enough to send, and cuts it, with what Windows has for
// that. Beside lock.h in the library that is built with exceptions.

struct VideoOrder {
  std::wstring from, to;
  // The part to keep, in milliseconds. All of it when |end| is 0.
  int64_t start = 0, end = 0;
  bool mute = false;
};

// Writes it to |order.to| as MP4 in 720p. The answer comes to |window| as
// |message|, with |id| and 1 when it worked.
void ShrinkVideo(HWND window, UINT message, WPARAM id, const VideoOrder& order);

// The same, and waits for it.
bool ShrinkVideoNow(const VideoOrder& order);

#endif  // RUNNER_VIDEO_H_
