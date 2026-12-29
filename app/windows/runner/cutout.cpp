#include "cutout.h"

#include <winrt/Windows.AI.MachineLearning.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Foundation.Metadata.h>
#include <winrt/Windows.Foundation.h>

#include <algorithm>
#include <filesystem>
#include <memory>
#include <thread>
#include <utility>

namespace ml = winrt::Windows::AI::MachineLearning;

namespace {

constexpr size_t kPixels = size_t{kCutoutSide} * kCutoutSide;

std::vector<uint8_t> Look(const std::wstring& path,
                          const std::vector<uint8_t>& pixels) {
  // All red ones first, then the green and the blue ones, from -0.5 to 0.5.
  std::vector<float> seen(3 * kPixels);
  for (size_t i = 0; i < kPixels; i++) {
    for (size_t c = 0; c < 3; c++) {
      seen[c * kPixels + i] = pixels[4 * i + c] / 255.0f - 0.5f;
    }
  }
  const auto model = ml::LearningModel::LoadFromFilePath(winrt::hstring{
      std::filesystem::path(path).make_preferred().wstring()});
  const ml::LearningModelSession session{
      model, ml::LearningModelDevice{ml::LearningModelDeviceKind::Cpu}};
  const ml::LearningModelBinding binding{session};
  const int64_t side = kCutoutSide;
  binding.Bind(model.InputFeatures().GetAt(0).Name(),
               ml::TensorFloat::CreateFromArray({1, 3, side, side}, seen));
  const auto said = session.Evaluate(binding, L"")
                        .Outputs()
                        .Lookup(model.OutputFeatures().GetAt(0).Name())
                        .as<ml::TensorFloat>()
                        .GetAsVectorView();
  std::vector<float> sure(kPixels);
  if (said.Size() != kPixels || said.GetMany(0, sure) != kPixels) return {};
  std::vector<uint8_t> mask(kPixels);
  std::transform(sure.begin(), sure.end(), mask.begin(), [](float s) {
    return static_cast<uint8_t>(std::clamp(s, 0.0f, 1.0f) * 255.0f + 0.5f);
  });
  return mask;
}

}  // namespace

bool CutoutIsThere() {
  try {
    return winrt::Windows::Foundation::Metadata::ApiInformation::
        IsApiContractPresent(
            L"Windows.AI.MachineLearning.MachineLearningContract", 3);
  } catch (const winrt::hresult_error&) {
    return false;
  }
}

std::vector<uint8_t> CutOutNow(const std::wstring& model,
                               const std::vector<uint8_t>& pixels) {
  if (pixels.size() != 4 * kPixels) return {};
  std::vector<uint8_t> mask;
  winrt::init_apartment();
  try {
    mask = Look(model, pixels);
  } catch (const winrt::hresult_error&) {
    // The file isn't what it should be, or there is not enough memory.
  } catch (const std::bad_alloc&) {
  }
  winrt::uninit_apartment();
  return mask;
}

void CutOut(HWND window, UINT message, WPARAM id, std::wstring model,
            std::vector<uint8_t> pixels) {
  std::thread([=, model = std::move(model), pixels = std::move(pixels)] {
    auto mask =
        std::make_unique<std::vector<uint8_t>>(CutOutNow(model, pixels));
    if (::PostMessageW(window, message, id,
                       reinterpret_cast<LPARAM>(mask.get()))) {
      mask.release();
    }
  }).detach();
}
