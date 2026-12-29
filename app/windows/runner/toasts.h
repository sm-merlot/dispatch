#ifndef RUNNER_TOASTS_H_
#define RUNNER_TOASTS_H_

#include <functional>
#include <string>

// Notifications that Windows keeps in its list until they are read. Beside
// lock.h in the library that is built with exceptions.

struct Toast {
  std::wstring title, body;
  // Of those that go away together.
  std::wstring group;
  // Opened when it is clicked, also when the app doesn't run any more.
  std::wstring link;
  // It means nothing after a minute.
  bool brief = false;
};

// Whether the user lets the app show any.
bool ToastsAllowed();
void ShowToast(const Toast& toast);
// Takes those away of whose group |gone| says so.
void RemoveToasts(const std::function<bool(const std::wstring&)>& gone);

#endif  // RUNNER_TOASTS_H_
