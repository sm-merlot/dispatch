#include "desktop.h"

#include <flutter/standard_method_codec.h>
#include <flutter/method_result_functions.h>
#include <strsafe.h>

#include <utility>

#include "lock.h"
#include "resource.h"

namespace {

constexpr UINT kIconMessage = WM_APP + 1;
constexpr UINT kHelloMessage = WM_APP + 2;
constexpr UINT kIconId = 1;
constexpr UINT_PTR kQuitTimer = 0x51;
constexpr wchar_t kRun[] = L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr wchar_t kName[] = L"Dispatch";

std::wstring Wide(const std::string& text) {
  if (text.empty()) return L"";
  const int size = static_cast<int>(text.size());
  const int length =
      ::MultiByteToWideChar(CP_UTF8, 0, text.data(), size, nullptr, 0);
  std::wstring wide(length, L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, text.data(), size, wide.data(), length);
  return wide;
}

std::string Text(const flutter::EncodableMap& map, const char* key) {
  const auto found = map.find(flutter::EncodableValue(key));
  if (found == map.end()) return "";
  const auto* text = std::get_if<std::string>(&found->second);
  return text ? *text : "";
}

bool Flag(const flutter::EncodableMap& map, const char* key) {
  const auto found = map.find(flutter::EncodableValue(key));
  if (found == map.end()) return false;
  const auto* flag = std::get_if<bool>(&found->second);
  return flag && *flag;
}

// As much as fits, and not half of an emoji at the end.
void Fit(wchar_t* to, size_t room, std::wstring text) {
  if (text.size() >= room) {
    text.resize(room - 2);
    if (!text.empty() && IS_HIGH_SURROGATE(text.back())) text.pop_back();
    text += L'\u2026';
  }
  ::StringCchCopyW(to, room, text.c_str());
}

NOTIFYICONDATAW Icon(HWND window) {
  NOTIFYICONDATAW data = {};
  data.cbSize = sizeof(data);
  data.hWnd = window;
  data.uID = kIconId;
  return data;
}

bool StartsWithWindows() {
  return ::RegGetValueW(HKEY_CURRENT_USER, kRun, kName, RRF_RT_REG_SZ, nullptr,
                        nullptr, nullptr) == ERROR_SUCCESS;
}

void StartWithWindows(bool on) {
  if (!on) {
    ::RegDeleteKeyValueW(HKEY_CURRENT_USER, kRun, kName);
    return;
  }
  wchar_t path[MAX_PATH];
  const DWORD length = ::GetModuleFileNameW(nullptr, path, MAX_PATH);
  if (length == 0 || length == MAX_PATH) return;
  const std::wstring command = L"\"" + std::wstring(path) + L"\" --hidden";
  ::RegSetKeyValueW(HKEY_CURRENT_USER, kRun, kName, REG_SZ, command.c_str(),
                    static_cast<DWORD>((command.size() + 1) * sizeof(wchar_t)));
}

}  // namespace

Desktop::Desktop(HWND window, flutter::BinaryMessenger* messenger,
                 std::string link)
    : window_(window),
      link_(std::move(link)),
      taskbar_created_(::RegisterWindowMessageW(L"TaskbarCreated")) {
  const auto channel = [messenger](const char* name) {
    return std::make_unique<Channel>(
        messenger, name, &flutter::StandardMethodCodec::GetInstance());
  };
  app_ = channel("dispatch/windows");
  push_ = channel("dispatch/push");
  links_ = channel("dispatch/links");
  call_ = channel("dispatch/call");
  lock_ = channel("dispatch/lock");

  app_->SetMethodCallHandler([this](const auto& call, auto result) {
    const auto* about = std::get_if<flutter::EncodableMap>(call.arguments());
    const auto* on = std::get_if<bool>(call.arguments());
    if (call.method_name() == "icon" && about) {
      keeps_ = Flag(*about, "keeps");
      open_ = Wide(Text(*about, "open"));
      quit_ = Wide(Text(*about, "quit"));
      ShowIcon();
      result->Success();
    } else if (call.method_name() == "startup") {
      if (on) StartWithWindows(*on);
      result->Success(Value(StartsWithWindows()));
    } else if (call.method_name() == "front") {
      Front();
      result->Success();
    } else {
      result->NotImplemented();
    }
  });
  push_->SetMethodCallHandler([this](const auto& call, auto result) {
    const auto* about = std::get_if<flutter::EncodableMap>(call.arguments());
    if (call.method_name() == "start") {
      result->Success(Value(true));
    } else if (call.method_name() == "note" && about) {
      Note(*about);
      result->Success();
    } else if (call.method_name() == "showing" && about) {
      const auto session = about->find(Value("session"));
      const auto shown = noted_.find(Value("session"));
      if (session != about->end() && shown != noted_.end() &&
          session->second == shown->second &&
          Text(*about, "account") == Text(noted_, "account")) {
        ClearNote();
      }
      result->Success();
    } else {
      result->NotImplemented();
    }
  });
  links_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() != "take") return result->NotImplemented();
    if (link_.empty()) return result->Success();
    result->Success(Value(std::exchange(link_, "")));
  });
  call_->SetMethodCallHandler([](const auto& call, auto result) {
    const auto* on = std::get_if<bool>(call.arguments());
    if (call.method_name() != "awake") return result->NotImplemented();
    ::SetThreadExecutionState(
        ES_CONTINUOUS |
        (on && *on ? ES_SYSTEM_REQUIRED | ES_DISPLAY_REQUIRED : 0));
    result->Success();
  });
  lock_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "hide") return result->Success();
    const bool ask = call.method_name() == "ask";
    if (!ask && call.method_name() != "able") return result->NotImplemented();
    asked_[++last_asked_] = std::move(result);
    if (ask) {
      AskHello(window_, kHelloMessage, last_asked_, kName);
    } else {
      HelloIsThere(window_, kHelloMessage, last_asked_);
    }
  });
}

Desktop::~Desktop() {
  NOTIFYICONDATAW data = Icon(window_);
  if (icon_) ::Shell_NotifyIconW(NIM_DELETE, &data);
}

std::optional<LRESULT> Desktop::Handle(UINT message, WPARAM wparam,
                                       LPARAM lparam) {
  if (message == taskbar_created_) {
    if (icon_) {
      icon_ = false;
      ShowIcon();
    }
    return std::nullopt;
  }
  switch (message) {
    case kIconMessage:
      switch (LOWORD(lparam)) {
        case NIN_SELECT:
        case NIN_KEYSELECT:
          Front();
          break;
        case WM_CONTEXTMENU:
          ShowMenu();
          break;
        case NIN_BALLOONUSERCLICK:
          Front();
          push_->InvokeMethod("tapped", std::make_unique<Value>(noted_));
          break;
      }
      return 0;
    case kHelloMessage: {
      const auto asked = asked_.find(wparam);
      if (asked == asked_.end()) return 0;
      const auto result = std::move(asked->second);
      asked_.erase(asked);
      result->Success(Value(lparam == 1));
      return 0;
    }
    case WM_CLOSE:
      if (keeps_ && !quitting_) {
        ::ShowWindow(window_, SW_HIDE);
        app_->InvokeMethod("closed", nullptr);
      } else {
        Quit();
      }
      return 0;
    case WM_TIMER:
      if (wparam != kQuitTimer) return std::nullopt;
      ::KillTimer(window_, kQuitTimer);
      ::DestroyWindow(window_);
      return 0;
    case WM_ENDSESSION:
      // Windows shuts down, or the installer asks for the files.
      if (wparam) quitting_ = true;
      return std::nullopt;
    case WM_COPYDATA: {
      const auto* data = reinterpret_cast<const COPYDATASTRUCT*>(lparam);
      if (data->dwData != kOpen || data->cbData > 4096) return std::nullopt;
      Front();
      if (data->cbData > 0) {
        link_.assign(static_cast<const char*>(data->lpData), data->cbData);
        links_->InvokeMethod("opened", nullptr);
      }
      return TRUE;
    }
  }
  return std::nullopt;
}

void Desktop::Front() {
  if (!::IsWindowVisible(window_)) ::ShowWindow(window_, SW_SHOW);
  if (::IsIconic(window_)) ::ShowWindow(window_, SW_RESTORE);
  ::SetForegroundWindow(window_);
}

// The app still has something to do, such as starting an update. Not for long.
void Desktop::Quit() {
  if (leaving_) return;
  leaving_ = true;
  ::ShowWindow(window_, SW_HIDE);
  ::SetTimer(window_, kQuitTimer, 5000, nullptr);
  const HWND window = window_;
  const auto done = [window] { ::SetTimer(window, kQuitTimer, 1, nullptr); };
  app_->InvokeMethod(
      "quit", nullptr,
      std::make_unique<flutter::MethodResultFunctions<Value>>(
          [done](const Value*) { done(); },
          [done](const std::string&, const std::string&, const Value*) {
            done();
          },
          done));
}

void Desktop::ShowIcon() {
  NOTIFYICONDATAW data = Icon(window_);
  if (icon_) return;
  data.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP | NIF_SHOWTIP;
  data.uCallbackMessage = kIconMessage;
  data.hIcon = static_cast<HICON>(::LoadImageW(
      ::GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON), IMAGE_ICON,
      ::GetSystemMetrics(SM_CXSMICON), ::GetSystemMetrics(SM_CYSMICON),
      LR_SHARED));
  Fit(data.szTip, ARRAYSIZE(data.szTip), kName);
  icon_ = ::Shell_NotifyIconW(NIM_ADD, &data);
  if (!icon_) return;
  data.uVersion = NOTIFYICON_VERSION_4;
  ::Shell_NotifyIconW(NIM_SETVERSION, &data);
}

void Desktop::ShowMenu() {
  HMENU menu = ::CreatePopupMenu();
  ::AppendMenuW(menu, MF_STRING, 1, open_.c_str());
  ::AppendMenuW(menu, MF_STRING, 2, quit_.c_str());
  ::SetMenuDefaultItem(menu, 1, FALSE);
  POINT at;
  ::GetCursorPos(&at);
  // Else the menu stays when the user clicks elsewhere.
  ::SetForegroundWindow(window_);
  const int chosen =
      ::TrackPopupMenu(menu, TPM_RETURNCMD | TPM_NONOTIFY | TPM_RIGHTBUTTON,
                       at.x, at.y, 0, window_, nullptr);
  ::DestroyMenu(menu);
  if (chosen == 1) Front();
  if (chosen == 2) Quit();
}

void Desktop::Note(const flutter::EncodableMap& about) {
  if (!icon_) return;
  noted_ = about;
  NOTIFYICONDATAW data = Icon(window_);
  data.uFlags = NIF_INFO;
  data.dwInfoFlags = NIIF_USER | NIIF_LARGE_ICON;
  data.hBalloonIcon = static_cast<HICON>(::LoadImageW(
      ::GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON), IMAGE_ICON,
      ::GetSystemMetrics(SM_CXICON), ::GetSystemMetrics(SM_CYICON), LR_SHARED));
  Fit(data.szInfoTitle, ARRAYSIZE(data.szInfoTitle),
      Wide(Text(about, "title")));
  std::wstring body = Wide(Text(about, "body"));
  // Without any, Windows shows nothing.
  Fit(data.szInfo, ARRAYSIZE(data.szInfo), body.empty() ? L" " : body);
  ::Shell_NotifyIconW(NIM_MODIFY, &data);
}

void Desktop::ClearNote() {
  noted_.clear();
  NOTIFYICONDATAW data = Icon(window_);
  data.uFlags = NIF_INFO;
  if (icon_) ::Shell_NotifyIconW(NIM_MODIFY, &data);
}
