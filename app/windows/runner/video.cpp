#include "video.h"

#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Media.MediaProperties.h>
#include <winrt/Windows.Media.Transcoding.h>
#include <winrt/Windows.Storage.h>

#include <algorithm>
#include <chrono>
#include <filesystem>
#include <thread>

namespace mp = winrt::Windows::Media::MediaProperties;
namespace mt = winrt::Windows::Media::Transcoding;
namespace ws = winrt::Windows::Storage;

namespace {

constexpr uint32_t kShortSide = 720, kBitrate = 2'500'000;

ws::StorageFile Create(const std::filesystem::path& path) {
  const auto folder = ws::StorageFolder::GetFolderFromPathAsync(
                          winrt::hstring{path.parent_path().wstring()})
                          .get();
  return folder
      .CreateFileAsync(winrt::hstring{path.filename().wstring()},
                       ws::CreationCollisionOption::ReplaceExisting)
      .get();
}

bool Shrink(const VideoOrder& order) {
  // Windows.Storage only takes backslashes.
  const auto from = ws::StorageFile::GetFileFromPathAsync(
                        winrt::hstring{std::filesystem::path(order.from)
                                           .make_preferred()
                                           .wstring()})
                        .get();
  const auto was = mp::MediaEncodingProfile::CreateFromFileAsync(from).get();
  if (!was.Video() || !was.Video().Width() || !was.Video().Height()) {
    return false;
  }
  auto will = mp::MediaEncodingProfile::CreateMp4(
      mp::VideoEncodingQuality::HD720p);
  const uint32_t width = was.Video().Width(), height = was.Video().Height();
  const double by =
      std::min(1.0, double{kShortSide} / std::min(width, height));
  // H.264 wants even ones.
  const auto even = [by](uint32_t side) {
    return std::max(2u, static_cast<uint32_t>(side * by / 2 + 0.5) * 2);
  };
  will.Video().Width(even(width));
  will.Video().Height(even(height));
  will.Video().Bitrate(kBitrate);
  if (order.mute || !was.Audio()) will.Audio(nullptr);

  mt::MediaTranscoder transcoder;
  if (order.end > 0) {
    transcoder.TrimStartTime(std::chrono::milliseconds(order.start));
    transcoder.TrimStopTime(std::chrono::milliseconds(order.end));
  }
  const auto ready =
      transcoder
          .PrepareFileTranscodeAsync(
              from, Create(std::filesystem::path(order.to).make_preferred()),
              will)
          .get();
  if (!ready.CanTranscode()) return false;
  ready.TranscodeAsync().get();
  return true;
}

}  // namespace

bool ShrinkVideoNow(const VideoOrder& order) {
  winrt::init_apartment();
  bool done = false;
  try {
    done = Shrink(order);
  } catch (const winrt::hresult_error&) {
    // Something Windows can't play: it goes as it is.
  }
  winrt::uninit_apartment();
  return done;
}

void ShrinkVideo(HWND window, UINT message, WPARAM id,
                 const VideoOrder& order) {
  std::thread([=] {
    ::PostMessageW(window, message, id, ShrinkVideoNow(order) ? 1 : 0);
  }).detach();
}
