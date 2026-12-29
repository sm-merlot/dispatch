#ifndef RUNNER_SOUNDS_H_
#define RUNNER_SOUNDS_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>
#include <wrl/client.h>
#include <xaudio2.h>

#include <map>
#include <memory>
#include <string>
#include <vector>

// What is in a WAV file. No samples when it can't be read.
struct Wave {
  WAVEFORMATEX format;
  std::vector<uint8_t> samples;
};
Wave ReadWave(const std::vector<uint8_t>& file);

// The short sounds of the games. Talks to lib/sound/sounds.dart.
class Sounds {
 public:
  explicit Sounds(flutter::BinaryMessenger* messenger);
  ~Sounds();

 private:
  bool Load(const flutter::EncodableMap& files);
  void Play(const std::string& name, float loud, float side);
  // One that is free, or else the one that has played longest.
  IXAudio2SourceVoice* Voice(const WAVEFORMATEX& format);

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  Microsoft::WRL::ComPtr<IXAudio2> audio_;
  IXAudio2MasteringVoice* out_ = nullptr;
  UINT32 channels_ = 0;
  std::map<std::string, Wave> sounds_;
  // All of the format of the first sound: they all have the same.
  std::vector<IXAudio2SourceVoice*> voices_;
  size_t next_ = 0;
};

#endif  // RUNNER_SOUNDS_H_
