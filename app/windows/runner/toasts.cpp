#include "toasts.h"

#include <winrt/Windows.Data.Xml.Dom.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.UI.Notifications.h>

#include <chrono>
#include <set>

namespace xml = winrt::Windows::Data::Xml::Dom;
namespace un = winrt::Windows::UI::Notifications;

namespace {

// windows/installer.iss tells Windows its name and icon.
constexpr wchar_t kApp[] = L"scme0.Dispatch";

// Without what XML can't have, and not half of an emoji at the end: Windows
// takes no more than 5 KB in all.
winrt::hstring Clean(const std::wstring& text) {
  std::wstring clean;
  for (const wchar_t c : text) {
    if (c >= 0x20 || c == L'\n') clean += c;
    if (clean.size() == 400) {
      if (clean.back() >= 0xD800 && clean.back() < 0xDC00) clean.pop_back();
      clean += L'\u2026';
      break;
    }
  }
  return winrt::hstring{clean};
}

}  // namespace

bool ToastsAllowed() {
  try {
    return un::ToastNotificationManager::CreateToastNotifier(kApp).Setting() ==
           un::NotificationSetting::Enabled;
  } catch (const winrt::hresult_error&) {
    // Windows doesn't know the app before its first one.
    return true;
  }
}

void ShowToast(const Toast& toast) {
  try {
    xml::XmlDocument document;
    document.LoadXml(
        L"<toast activationType='protocol'><visual>"
        L"<binding template='ToastGeneric'><text/><text/></binding>"
        L"</visual></toast>");
    document.DocumentElement().SetAttribute(L"launch",
                                            winrt::hstring{toast.link});
    const auto texts = document.GetElementsByTagName(L"text");
    texts.Item(0).InnerText(Clean(toast.title));
    texts.Item(1).InnerText(Clean(toast.body));
    un::ToastNotification notification{document};
    notification.Group(winrt::hstring{toast.group});
    if (toast.brief) {
      notification.ExpirationTime(winrt::clock::now() +
                                  std::chrono::minutes(1));
    }
    un::ToastNotificationManager::CreateToastNotifier(kApp).Show(notification);
  } catch (const winrt::hresult_error&) {
    // None then: the chat has it.
  }
}

void RemoveToasts(const std::function<bool(const std::wstring&)>& gone) {
  try {
    const auto history = un::ToastNotificationManager::History();
    std::set<std::wstring> groups;
    for (const auto& toast : history.GetHistory(kApp)) {
      groups.emplace(toast.Group());
    }
    for (const auto& group : groups) {
      if (!group.empty() && gone(group)) history.RemoveGroup(group, kApp);
    }
  } catch (const winrt::hresult_error&) {
    // There were none yet.
  }
}
