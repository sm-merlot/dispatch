#ifndef RUNNER_DESKTOP_H_
#define RUNNER_DESKTOP_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>
#include <shellapi.h>

#include <map>
#include <memory>
#include <optional>
#include <string>

// What the app has of the Windows desktop beside its window: the icon by the
// clock, notifications, starting with Windows, links to invitations, and a
// screen that stays on during a call, Windows Hello, smaller videos, and
// stickers of a picture. Talks to
// lib/windows.dart, lib/push/push.dart, lib/chat/sign_up.dart,
// lib/calls/system.dart, lib/ui/app_lock.dart,
// lib/files/shrink.dart and lib/stickers/cut.dart.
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
  // From a second start, or this one: an invitation, or a notification.
  void Open(std::string link);
  void Quit();

  HWND window_;
  std::unique_ptr<Channel> app_, push_, links_, call_, lock_, video_, cutout_;

  // What waits for Windows Hello, a smaller video or a mask, by its number.
  std::map<WPARAM, std::unique_ptr<flutter::MethodResult<Value>>> asked_;
  WPARAM last_asked_ = 0;
  std::string link_;
  // The notification that started the app, until it is asked for.
  std::string tapped_;
  bool listens_ = false;

  bool icon_ = false;
  // Closing the window leaves the app running.
  bool keeps_ = false;
  // The next close is meant: Windows wants the app gone.
  bool quitting_ = false;
  // It is on its way out.
  bool leaving_ = false;
  std::wstring open_, quit_;
  UINT taskbar_created_;
};

#endif  // RUNNER_DESKTOP_H_
