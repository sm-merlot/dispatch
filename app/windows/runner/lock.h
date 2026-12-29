#ifndef RUNNER_LOCK_H_
#define RUNNER_LOCK_H_

#include <windows.h>

#include <string>

// Windows Hello: face, finger or PIN. A library of its own, as Microsoft's
// headers for it need exceptions, which the rest is built without.

// Whether the user has set it up. The answer comes to |window| as |message|,
// with |id| and 1 for yes.
void HelloIsThere(HWND window, UINT message, WPARAM id);

// Asks for it. The same answer; also yes when there is none to ask for.
void AskHello(HWND window, UINT message, WPARAM id, const std::wstring& why);

#endif  // RUNNER_LOCK_H_
