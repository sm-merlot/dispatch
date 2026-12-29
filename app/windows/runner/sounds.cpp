#include "sounds.h"

#include <flutter/standard_method_codec.h>

#include <algorithm>
#include <cstring>

namespace {

constexpr size_t kVoices = 12;

float Number(const flutter::EncodableValue& value) {
  const auto* number = std::get_if<double>(&value);
  return number ? static_cast<float>(*number) : 0.0f;
}

}  // namespace

Wave ReadWave(const std::vector<uint8_t>& file) {
  Wave wave = {};
  // After its head come parts with a name and a length.
  for (size_t at = 12; at + 8 <= file.size();) {
    uint32_t length;
    std::memcpy(&length, file.data() + at + 4, 4);
    const uint8_t* part = file.data() + at + 8;
    const size_t there = std::min<size_t>(length, file.size() - at - 8);
    if (!std::memcmp(file.data() + at, "fmt ", 4) && there >= 16) {
      std::memcpy(&wave.format, part, 16);
    } else if (!std::memcmp(file.data() + at, "data", 4)) {
      wave.samples.assign(part, part + there);
    }
    at += 8 + static_cast<size_t>(length) + (length & 1);
  }
  if (wave.format.nBlockAlign == 0) wave.samples.clear();
  return wave;
}

Sounds::Sounds(flutter::BinaryMessenger* messenger)
    : channel_(
          std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
              messenger, "dispatch/sounds",
              &flutter::StandardMethodCodec::GetInstance())) {
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "load") {
      const auto* files = std::get_if<flutter::EncodableMap>(call.arguments());
      if (files && Load(*files)) return result->Success();
      return result->Error("sound", "No sound here");
    }
    if (call.method_name() == "play") {
      const auto* said = std::get_if<flutter::EncodableList>(call.arguments());
      if (said && said->size() == 3) {
        if (const auto* name = std::get_if<std::string>(&(*said)[0])) {
          Play(*name, Number((*said)[1]), Number((*said)[2]));
        }
      }
      return result->Success();
    }
    result->NotImplemented();
  });
}

Sounds::~Sounds() {
  for (auto* voice : voices_) voice->DestroyVoice();
  if (out_) out_->DestroyVoice();
}

bool Sounds::Load(const flutter::EncodableMap& files) {
  if (!audio_) {
    if (FAILED(::XAudio2Create(&audio_))) return false;
    if (FAILED(audio_->CreateMasteringVoice(&out_))) {
      out_ = nullptr;
      audio_.Reset();
      return false;
    }
    XAUDIO2_VOICE_DETAILS details;
    out_->GetVoiceDetails(&details);
    channels_ = details.InputChannels;
  }
  for (const auto& [key, value] : files) {
    const auto* name = std::get_if<std::string>(&key);
    const auto* file = std::get_if<std::vector<uint8_t>>(&value);
    if (!name || !file || sounds_.count(*name)) continue;
    Wave sound = ReadWave(*file);
    if (sound.format.wFormatTag == WAVE_FORMAT_PCM &&
        sound.format.nChannels == 1 && !sound.samples.empty()) {
      sounds_[*name] = std::move(sound);
    }
  }
  return true;
}

IXAudio2SourceVoice* Sounds::Voice(const WAVEFORMATEX& format) {
  for (auto* voice : voices_) {
    XAUDIO2_VOICE_STATE state;
    voice->GetState(&state, XAUDIO2_VOICE_NOSAMPLESPLAYED);
    if (state.BuffersQueued == 0) return voice;
  }
  if (voices_.size() < kVoices) {
    IXAudio2SourceVoice* voice = nullptr;
    if (FAILED(audio_->CreateSourceVoice(&voice, &format))) return nullptr;
    voices_.push_back(voice);
    return voice;
  }
  auto* voice = voices_[next_++ % voices_.size()];
  voice->Stop();
  voice->FlushSourceBuffers();
  return voice;
}

void Sounds::Play(const std::string& name, float loud, float side) {
  const auto found = sounds_.find(name);
  if (!audio_ || found == sounds_.end()) return;
  const Wave& sound = found->second;
  auto* voice = Voice(sound.format);
  if (!voice) return;
  // The sides are the first two, also where there are more.
  std::vector<float> levels(channels_, 0.0f);
  levels[0] = 1.0f - std::max(0.0f, side * 0.6f);
  if (channels_ > 1) levels[1] = 1.0f - std::max(0.0f, -side * 0.6f);
  voice->SetOutputMatrix(nullptr, 1, channels_, levels.data());
  voice->SetVolume(loud);
  XAUDIO2_BUFFER buffer = {};
  buffer.Flags = XAUDIO2_END_OF_STREAM;
  buffer.AudioBytes = static_cast<UINT32>(sound.samples.size());
  buffer.pAudioData = sound.samples.data();
  if (SUCCEEDED(voice->SubmitSourceBuffer(&buffer))) voice->Start();
}
