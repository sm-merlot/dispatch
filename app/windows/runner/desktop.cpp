#include "desktop.h"

#include <flutter/standard_method_codec.h>
#include <flutter/method_result_functions.h>
#include <strsafe.h>

#include <functional>
#include <set>
#include <utility>

#include "cutout.h"
#include "lock.h"
#include "resource.h"
#include "text.h"
#include "toasts.h"
#include "video.h"

namespace {

constexpr UINT kIconMessage = WM_APP + 1;
constexpr UINT kAnswerMessage = WM_APP + 2;
constexpr UINT kMaskMessage = WM_APP + 3;
constexpr UINT kFramesMessage = WM_APP + 4;
constexpr UINT kIconId = 1;
constexpr UINT_PTR kQuitTimer = 0x51;
constexpr wchar_t kRun[] = L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr wchar_t kName[] = L"Dispatch";

bool Flag(const flutter::EncodableMap& map, const char* key) {
  const auto found = map.find(flutter::EncodableValue(key));
  if (found == map.end()) return false;
  const auto* flag = std::get_if<bool>(&found->second);
  return flag && *flag;
}

int64_t Number(const flutter::EncodableMap& map, const char* key) {
  const auto found = map.find(flutter::EncodableValue(key));
  return found == map.end() || found->second.IsNull()
             ? 0
             : found->second.LongValue();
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

// The notifications of an account all start with the same.
std::wstring Account(const std::string& account) {
  return std::to_wstring(std::hash<std::string>{}(account)) + L".";
}

// Those of one chat, or without one of the same |kind|.
std::wstring Group(const std::string& account, const std::string& session,
                   const std::string& kind) {
  if (session.empty()) return L"-." + Wide(kind);
  return Account(account) + std::to_wstring(std::hash<std::string>{}(session));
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
  video_ = channel("dispatch/video");
  cutout_ = channel("dispatch/cutout");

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
      listens_ = true;
      result->Success(Value(ToastsAllowed()));
      if (!tapped_.empty()) Open(std::exchange(tapped_, ""));
    } else if (call.method_name() == "note" && about) {
      const std::string kind = Text(*about, "kind");
      Toast toast;
      toast.title = Wide(Text(*about, "title"));
      toast.body = Wide(Text(*about, "body"));
      toast.group =
          Group(Text(*about, "account"), Text(*about, "session"), kind);
      toast.link = Wide(Text(*about, "link"));
      toast.brief = kind == "call";
      ShowToast(toast);
      result->Success();
    } else if (call.method_name() == "unread" && about) {
      const std::string account = Text(*about, "account");
      std::set<std::wstring> unread;
      const auto sessions = about->find(Value("sessions"));
      if (sessions != about->end()) {
        if (const auto* all =
                std::get_if<flutter::EncodableList>(&sessions->second)) {
          for (const auto& session : *all) {
            if (const auto* name = std::get_if<std::string>(&session)) {
              unread.insert(Group(account, *name, ""));
            }
          }
        }
      }
      RemoveToasts([&](const std::wstring& group) {
        return group.rfind(Account(account), 0) == 0 && !unread.count(group);
      });
      result->Success();
    } else if (call.method_name() == "showing" && about) {
      const auto session = about->find(Value("session"));
      // Null when neither a chat nor the alerts are on screen.
      if (session != about->end() && !session->second.IsNull()) {
        const std::wstring shown =
            Group(Text(*about, "account"), Text(*about, "session"), "alert");
        RemoveToasts(
            [&](const std::wstring& group) { return group == shown; });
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
      AskHello(window_, kAnswerMessage, last_asked_, kName);
    } else {
      HelloIsThere(window_, kAnswerMessage, last_asked_);
    }
  });
  video_->SetMethodCallHandler([this](const auto& call, auto result) {
    const auto* how = std::get_if<flutter::EncodableMap>(call.arguments());
    if (call.method_name() == "frames" && how) {
      asked_[++last_asked_] = std::move(result);
      TakeFrames(window_, kFramesMessage, last_asked_, Wide(Text(*how, "from")),
                 static_cast<int>(Number(*how, "count")),
                 static_cast<int>(Number(*how, "side")));
      return;
    }
    if (call.method_name() != "shrink" || !how) return result->NotImplemented();
    VideoOrder order;
    order.from = Wide(Text(*how, "from"));
    order.to = Wide(Text(*how, "to"));
    order.start = Number(*how, "start");
    order.end = Number(*how, "end");
    order.mute = Flag(*how, "mute");
    asked_[++last_asked_] = std::move(result);
    ShrinkVideo(window_, kAnswerMessage, last_asked_, order);
  });
  cutout_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "can") {
      return result->Success(Value(CutoutIsThere()));
    }
    const auto* how = std::get_if<flutter::EncodableMap>(call.arguments());
    if (call.method_name() != "mask" || !how) return result->NotImplemented();
    const auto found = how->find(Value("pixels"));
    const auto* pixels = found == how->end() ? nullptr
                                             : std::get_if<std::vector<uint8_t>>(
                                                   &found->second);
    if (!pixels) return result->Error("failed");
    asked_[++last_asked_] = std::move(result);
    CutOut(window_, kMaskMessage, last_asked_, Wide(Text(*how, "model")),
           *pixels);
  });
  if (!link.empty()) Open(std::move(link));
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
      }
      return 0;
    case kAnswerMessage: {
      const auto asked = asked_.find(wparam);
      if (asked == asked_.end()) return 0;
      const auto result = std::move(asked->second);
      asked_.erase(asked);
      result->Success(Value(lparam == 1));
      return 0;
    }
    case kMaskMessage: {
      const std::unique_ptr<std::vector<uint8_t>> mask(
          reinterpret_cast<std::vector<uint8_t>*>(lparam));
      const auto asked = asked_.find(wparam);
      if (asked == asked_.end() || !mask) return 0;
      const auto result = std::move(asked->second);
      asked_.erase(asked);
      if (mask->empty()) {
        result->Error("failed");
      } else {
        result->Success(Value(std::move(*mask)));
      }
      return 0;
    }
    case kFramesMessage: {
      const std::unique_ptr<VideoFrames> frames(
          reinterpret_cast<VideoFrames*>(lparam));
      const auto asked = asked_.find(wparam);
      if (asked == asked_.end() || !frames) return 0;
      const auto result = std::move(asked->second);
      asked_.erase(asked);
      flutter::EncodableList list;
      for (auto& frame : *frames) list.emplace_back(std::move(frame));
      result->Success(Value(std::move(list)));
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
        Open(std::string(static_cast<const char*>(data->lpData), data->cbData));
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

void Desktop::Open(std::string link) {
  if (link.rfind("com.scme0.dispatch:note?", 0) != 0) {
    link_ = std::move(link);
    links_->InvokeMethod("opened", nullptr);
  } else if (listens_) {
    push_->InvokeMethod("tapped", std::make_unique<Value>(link));
  } else {
    tapped_ = std::move(link);
  }
}
