#include "lock.h"

#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Security.Credentials.UI.h>

#include <userconsentverifierinterop.h>

// By their whole names: Windows' own headers have an AsyncStatus, too.
namespace wf = winrt::Windows::Foundation;
namespace ui = winrt::Windows::Security::Credentials::UI;

namespace {

// Calls |then| with how it is, on some thread.
template <typename Then>
void Check(Then then) {
  try {
    ui::UserConsentVerifier::CheckAvailabilityAsync().Completed(
        [then](const auto& asked, wf::AsyncStatus status) {
          then(status == wf::AsyncStatus::Completed
                   ? asked.GetResults()
                   : ui::UserConsentVerifierAvailability::DeviceBusy);
        });
  } catch (const winrt::hresult_error&) {
    then(ui::UserConsentVerifierAvailability::DeviceNotPresent);
  }
}

void Answer(HWND window, UINT message, WPARAM id, bool yes) {
  ::PostMessageW(window, message, id, yes ? 1 : 0);
}

}  // namespace

void HelloIsThere(HWND window, UINT message, WPARAM id) {
  Check([=](ui::UserConsentVerifierAvailability how) {
    Answer(window, message, id,
           how == ui::UserConsentVerifierAvailability::Available);
  });
}

void AskHello(HWND window, UINT message, WPARAM id, const std::wstring& why) {
  Check([=](ui::UserConsentVerifierAvailability how) {
    if (how != ui::UserConsentVerifierAvailability::Available) {
      // Busy is not gone.
      return Answer(window, message, id,
                    how != ui::UserConsentVerifierAvailability::DeviceBusy);
    }
    try {
      const auto verifier =
          winrt::get_activation_factory<ui::UserConsentVerifier,
                                        ::IUserConsentVerifierInterop>();
      wf::IAsyncOperation<ui::UserConsentVerificationResult> asking{nullptr};
      const winrt::hstring words{why};
      winrt::check_hresult(verifier->RequestVerificationForWindowAsync(
          window, static_cast<HSTRING>(winrt::get_abi(words)),
          winrt::guid_of<wf::IAsyncOperation<ui::UserConsentVerificationResult>>(),
          winrt::put_abi(asking)));
      asking.Completed([=](const auto& asked, wf::AsyncStatus status) {
        Answer(window, message, id,
               status == wf::AsyncStatus::Completed &&
                   asked.GetResults() ==
                       ui::UserConsentVerificationResult::Verified);
      });
    } catch (const winrt::hresult_error&) {
      Answer(window, message, id, false);
    }
  });
}
