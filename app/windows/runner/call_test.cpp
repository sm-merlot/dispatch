#include "call_test.h"

#include <flutter/standard_method_codec.h>
#include <functiondiscoverykeys_devpkey.h>
#include <propvarutil.h>

#include <fstream>
#include <iterator>
#include <vector>

#include "text.h"

using Microsoft::WRL::ComPtr;

namespace {

std::wstring Id(IMMDevice* device) {
  LPWSTR text = nullptr;
  if (FAILED(device->GetId(&text))) return L"";
  std::wstring id = text;
  ::CoTaskMemFree(text);
  return id;
}

std::wstring Name(IMMDevice* device) {
  ComPtr<IPropertyStore> about;
  if (FAILED(device->OpenPropertyStore(STGM_READ, &about))) return L"";
  PROPVARIANT value;
  ::PropVariantInit(&value);
  std::wstring name;
  if (SUCCEEDED(about->GetValue(PKEY_Device_FriendlyName, &value)) &&
      value.vt == VT_LPWSTR) {
    name = value.pwszVal;
  }
  ::PropVariantClear(&value);
  return name;
}

// The one that WebRTC calls |id|, or else the one with this name. Without an
// id the usual one for calls. Null when it isn't there.
ComPtr<IMMDevice> Find(EDataFlow flow, const std::wstring& id,
                       const std::wstring& name) {
  ComPtr<IMMDeviceEnumerator> all;
  if (FAILED(::CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr,
                                CLSCTX_ALL, IID_PPV_ARGS(&all)))) {
    return nullptr;
  }
  ComPtr<IMMDevice> found;
  if (id.empty() || id == L"default") {
    all->GetDefaultAudioEndpoint(flow, eCommunications, &found);
    return found;
  }
  ComPtr<IMMDeviceCollection> devices;
  UINT count = 0;
  if (FAILED(all->EnumAudioEndpoints(flow, DEVICE_STATE_ACTIVE, &devices)) ||
      FAILED(devices->GetCount(&count))) {
    return nullptr;
  }
  for (UINT i = 0; i < count; i++) {
    ComPtr<IMMDevice> device;
    if (FAILED(devices->Item(i, &device))) continue;
    if (Id(device.Get()) == id) return device;
    if (!found && !name.empty() && Name(device.Get()) == name) found = device;
  }
  return found;
}

}  // namespace

CallTest::CallTest(flutter::BinaryMessenger* messenger)
    : channel_(
          std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
              messenger, "dispatch/call_test",
              &flutter::StandardMethodCodec::GetInstance())) {
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    const auto* said = std::get_if<flutter::EncodableMap>(call.arguments());
    const auto text = [said](const char* key) {
      return said ? Wide(Text(*said, key)) : std::wstring();
    };
    if (call.method_name() == "play") {
      result->Success(flutter::EncodableValue(
          Play(text("path"), text("id"), text("name"))));
    } else if (call.method_name() == "listen") {
      result->Success(
          flutter::EncodableValue(Listen(text("id"), text("name"))));
    } else if (call.method_name() == "level") {
      float level = 0;
      if (meter_) meter_->GetPeakValue(&level);
      result->Success(flutter::EncodableValue(static_cast<double>(level)));
    } else if (call.method_name() == "stop") {
      Stop();
      result->Success();
    } else {
      result->NotImplemented();
    }
  });
}

CallTest::~CallTest() {
  Silence();
  Stop();
}

bool CallTest::Play(const std::wstring& path, const std::wstring& id,
                    const std::wstring& name) {
  Silence();
  const auto device = Find(eRender, id, name);
  if (!device) return false;
  std::ifstream file(path.c_str(), std::ios::binary);
  ring_ = ReadWave(std::vector<uint8_t>(std::istreambuf_iterator<char>(file),
                                        std::istreambuf_iterator<char>()));
  if (ring_.samples.empty()) return false;
  // How XAudio2 wants to be told which: as Windows' device interface.
  const std::wstring interface_id = L"\\\\?\\SWD#MMDEVAPI#" + Id(device.Get()) +
                                    L"#{e6327cad-dcec-4949-ae8a-991e976a79d2}";
  XAUDIO2_BUFFER buffer = {};
  buffer.Flags = XAUDIO2_END_OF_STREAM;
  buffer.AudioBytes = static_cast<UINT32>(ring_.samples.size());
  buffer.pAudioData = ring_.samples.data();
  if (SUCCEEDED(::XAudio2Create(&audio_)) &&
      SUCCEEDED(audio_->CreateMasteringVoice(
          &out_, XAUDIO2_DEFAULT_CHANNELS, XAUDIO2_DEFAULT_SAMPLERATE, 0,
          interface_id.c_str())) &&
      SUCCEEDED(audio_->CreateSourceVoice(&voice_, &ring_.format)) &&
      SUCCEEDED(voice_->SubmitSourceBuffer(&buffer)) &&
      SUCCEEDED(voice_->Start())) {
    return true;
  }
  Silence();
  return false;
}

void CallTest::Silence() {
  if (voice_) voice_->DestroyVoice();
  if (out_) out_->DestroyVoice();
  voice_ = nullptr;
  out_ = nullptr;
  audio_.Reset();
}

bool CallTest::Listen(const std::wstring& id, const std::wstring& name) {
  Stop();
  const auto device = Find(eCapture, id, name);
  if (!device) return false;
  WAVEFORMATEX* format = nullptr;
  bool listens =
      SUCCEEDED(device->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr,
                                 &listening_)) &&
      SUCCEEDED(device->Activate(__uuidof(IAudioMeterInformation), CLSCTX_ALL,
                                 nullptr, &meter_)) &&
      SUCCEEDED(listening_->GetMixFormat(&format)) &&
      // Nobody reads what it hears, so it needs no more than a moment's room.
      SUCCEEDED(listening_->Initialize(AUDCLNT_SHAREMODE_SHARED, 0, 1000000, 0,
                                       format, nullptr)) &&
      SUCCEEDED(listening_->Start());
  ::CoTaskMemFree(format);
  if (!listens) Stop();
  return listens;
}

void CallTest::Stop() {
  if (listening_) listening_->Stop();
  meter_.Reset();
  listening_.Reset();
}
