// Tries video.h without the app: video_test <from> <to> [<start> <end> [mute]]
#include <cstdlib>

#include "../runner/video.h"

int wmain(int count, wchar_t** said) {
  if (count < 3) return 2;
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
