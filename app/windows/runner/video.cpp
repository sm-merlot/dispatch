#include "video.h"

#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Graphics.Imaging.h>
#include <winrt/Windows.Media.Editing.h>
#include <winrt/Windows.Media.MediaProperties.h>
#include <winrt/Windows.Media.Transcoding.h>
#include <winrt/Windows.Storage.Streams.h>
#include <winrt/Windows.Storage.h>

#include <algorithm>
#include <chrono>
#include <filesystem>
#include <fstream>
#include <memory>
#include <string>
#include <thread>
#include <utility>
#include <vector>

namespace me = winrt::Windows::Media::Editing;
namespace mp = winrt::Windows::Media::MediaProperties;
namespace mt = winrt::Windows::Media::Transcoding;
namespace ws = winrt::Windows::Storage;
namespace wf = winrt::Windows::Foundation;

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

uint64_t Number(std::fstream& file, int bytes) {
  uint64_t number = 0;
  for (int i = 0; i < bytes; i++) {
    number = number << 8 | static_cast<uint8_t>(file.get());
  }
  return number;
}

// Windows takes along what a phone wrote into the video: where it was filmed,
// for one. MP4 is made of boxes, with a size and a name of four letters. Those
// between |at| and |end| that hold such things become empty space, so that
// nothing else moves. False when the file isn't as it should be.
bool Forget(std::fstream& file, uint64_t at, uint64_t end) {
  while (at + 8 <= end) {
    file.seekg(at);
    uint64_t size = Number(file, 4), head = 8;
    std::string name(4, ' ');
    file.read(name.data(), 4);
    if (size == 1) {
      size = Number(file, 8);
      head = 16;
    } else if (size == 0) {
      size = end - at;
    }
    if (!file || size < head || size > end - at) return false;
    if (name == "moov" || name == "trak") {
      if (!Forget(file, at + head, at + size)) return false;
    } else if (name == "udta" || name == "meta" || name == "uuid") {
      file.seekp(at + 4);
      file.write("free", 4);
      file.seekp(at + head);
      const std::vector<char> nothing(static_cast<size_t>(size - head));
      file.write(nothing.data(), nothing.size());
      if (!file) return false;
    }
    at += size;
  }
  return true;
}

bool Forget(const std::filesystem::path& path) {
  std::fstream file(path, std::ios::binary | std::ios::in | std::ios::out);
  if (!file || !Forget(file, 0, std::filesystem::file_size(path))) return false;
  file.close();
  return !file.fail();
}

ws::StorageFile Find(const std::wstring& path) {
  // Windows.Storage only takes backslashes.
  return ws::StorageFile::GetFileFromPathAsync(
             winrt::hstring{
                 std::filesystem::path(path).make_preferred().wstring()})
      .get();
}

VideoFrames Take(const std::wstring& from, int count, int side) {
  const auto clip = me::MediaClip::CreateFromFileAsync(Find(from)).get();
  const auto about = clip.GetVideoEncodingProperties();
  if (!about.Width() || !about.Height()) return {};
  me::MediaComposition film;
  film.Clips().Append(clip);
  const auto length = film.Duration();
  std::vector<wf::TimeSpan> times;
  for (int i = 0; i < count; i++) {
    // The very first is often black.
    times.push_back(count == 1 ? std::min<wf::TimeSpan>(
                                     length / 2, std::chrono::seconds(1))
                               : length * (2 * i + 1) / (2 * count));
  }
  // The side that is 0 follows from the other.
  const bool wide = about.Width() >= about.Height();
  const auto pictures =
      film.GetThumbnailsAsync(std::move(times), wide ? side : 0,
                              wide ? 0 : side,
                              me::VideoFramePrecision::NearestKeyFrame)
          .get();
  VideoFrames frames;
  for (const auto& picture : pictures) {
    const auto size = static_cast<uint32_t>(picture.Size());
    ws::Streams::DataReader reader(picture.GetInputStreamAt(0));
    reader.LoadAsync(size).get();
    std::vector<uint8_t> bytes(size);
    reader.ReadBytes(bytes);
    frames.push_back(std::move(bytes));
  }
  return frames;
}

bool Shrink(const VideoOrder& order) {
  const auto from = Find(order.from);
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
  const auto to = std::filesystem::path(order.to).make_preferred();
  const auto ready =
      transcoder.PrepareFileTranscodeAsync(from, Create(to), will).get();
  if (!ready.CanTranscode()) return false;
  ready.TranscodeAsync().get();
  return Forget(to);
}

}  // namespace

bool ShrinkVideoNow(const VideoOrder& order) {
  winrt::init_apartment();
  bool done = false;
  try {
    done = Shrink(order);
  } catch (const winrt::hresult_error&) {
    // Something Windows can't play: it goes as it is.
  } catch (const std::filesystem::filesystem_error&) {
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

VideoFrames TakeFramesNow(const std::wstring& from, int count, int side) {
  winrt::init_apartment();
  VideoFrames frames;
  try {
    frames = Take(from, count, side);
  } catch (const winrt::hresult_error&) {
    // Something Windows can't play.
  }
  winrt::uninit_apartment();
  return frames;
}

void TakeFrames(HWND window, UINT message, WPARAM id, std::wstring from,
                int count, int side) {
  std::thread([=] {
    auto frames =
        std::make_unique<VideoFrames>(TakeFramesNow(from, count, side));
    if (::PostMessageW(window, message, id,
                       reinterpret_cast<LPARAM>(frames.get()))) {
      frames.release();
    }
  }).detach();
}
