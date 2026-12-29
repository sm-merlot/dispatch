#ifndef RUNNER_DESKTOP_H_
#define RUNNER_DESKTOP_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>
#include <shellapi.h>

#include <memory>
#include <optional>
#include <string>

// What the app has of the Windows desktop beside its window: the icon by the
// clock, notifications, starting with Windows, links to invitations, and a
// screen that stays on during a call. Talks to lib/windows.dart,
// lib/push/push.dart, lib/chat/sign_up.dart and lib/calls/system.dart.
class Desktop {
 public:
  // What a second start hands to the one that runs, with a link or empty.
  static constexpr ULONG_PTR kOpen = 0x44495350;

  Desktop(HWND window, flutter::BinaryMessenger* messenger, std::string link);
  ~Desktop();

  // Before Flutter gets the message. A result when that is all there is to do.
  std::optional<LRESULT> Handle(UINT message, WPARAM wparam, LPARAM lparam);

 private:
  using Value = flutter::EncodableValue;
  using Channel = flutter::MethodChannel<Value>;

  void Front();
  void ShowIcon();
  void ShowMenu();
  void Note(const flutter::EncodableMap& about);
  void ClearNote();
  void Quit();

  HWND window_;
  std::unique_ptr<Channel> app_, push_, links_, call_;
  std::string link_;

  bool icon_ = false;
  // Closing the window leaves the app running.
  bool keeps_ = false;
  // The next close is meant: Windows wants the app gone.
  bool quitting_ = false;
  // It is on its way out.
  bool leaving_ = false;
  std::wstring open_, quit_;
  UINT taskbar_created_;

  // What the notification on screen is about.
  flutter::EncodableMap noted_;
};

#endif  // RUNNER_DESKTOP_H_
