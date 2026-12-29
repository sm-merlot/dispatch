// Tries cutout.h without the app: cutout_test <model> <picture> <mask>, both as
// bare pixels.
#include <fstream>
#include <iterator>

#include "../runner/cutout.h"

int wmain(int count, wchar_t** said) {
  if (count != 4) return 2;
  if (!CutoutIsThere()) return 3;
  std::ifstream in(said[2], std::ios::binary);
  const std::vector<uint8_t> pixels{std::istreambuf_iterator<char>(in), {}};
  const auto mask = CutOutNow(said[1], pixels);
  if (mask.empty()) return 1;
  std::ofstream(said[3], std::ios::binary)
      .write(reinterpret_cast<const char*>(mask.data()), mask.size());
  return 0;
}
