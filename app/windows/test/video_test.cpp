// Tries video.h without the app: video_test <from> <to> [<start> <end> [mute]],
// or video_test frames <from> <to>, which writes <to>0, <to>1 and so on.
#include <cstdlib>
#include <fstream>

#include "../runner/video.h"

int wmain(int count, wchar_t** said) {
  if (count < 3) return 2;
  if (std::wstring(said[1]) == L"frames") {
    if (count < 4) return 2;
    const auto frames = TakeFramesNow(said[2], 10, 240);
    for (size_t i = 0; i < frames.size(); i++) {
      std::ofstream(said[3] + std::to_wstring(i), std::ios::binary)
          .write(reinterpret_cast<const char*>(frames[i].data()),
                 frames[i].size());
    }
    return frames.size() == 10 ? 0 : 1;
  }
  VideoOrder order;
  order.from = said[1];
  order.to = said[2];
  if (count > 4) {
    order.start = _wtoi64(said[3]);
    order.end = _wtoi64(said[4]);
  }
  order.mute = count > 5;
  return ShrinkVideoNow(order) ? 0 : 1;
}
