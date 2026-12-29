#ifndef RUNNER_CALL_TEST_H_
#define RUNNER_CALL_TEST_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>
#include <audioclient.h>
#include <endpointvolume.h>
#include <mmdeviceapi.h>
#include <wrl/client.h>
#include <xaudio2.h>

#include <memory>
#include <string>

#include "sounds.h"

// Tries the speakers and the microphone in the settings, without a call. Talks
// to lib/calls/preview.dart.
class CallTest {
 public:
  explicit CallTest(flutter::BinaryMessenger* messenger);
  ~CallTest();

 private:
  bool Play(const std::wstring& path, const std::wstring& id,
            const std::wstring& name);
  void Silence();
  bool Listen(const std::wstring& id, const std::wstring& name);
  void Stop();

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;

  Microsoft::WRL::ComPtr<IXAudio2> audio_;
  IXAudio2MasteringVoice* out_ = nullptr;
  IXAudio2SourceVoice* voice_ = nullptr;
  Wave ring_ = {};

  // The meter only moves while someone listens.
  Microsoft::WRL::ComPtr<IAudioClient> listening_;
  Microsoft::WRL::ComPtr<IAudioMeterInformation> meter_;
};

#endif  // RUNNER_CALL_TEST_H_
