#include "lock.h"

#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Security.Credentials.UI.h>

#include <userconsentverifierinterop.h>

using winrt::Windows::Foundation::AsyncStatus;
using winrt::Windows::Foundation::IAsyncOperation;
using namespace winrt::Windows::Security::Credentials::UI;

namespace {

// Calls |then| with how it is, on some thread.
template <typename Then>
void Check(Then then) {
  try {
    UserConsentVerifier::CheckAvailabilityAsync().Completed(
        [then](const auto& asked, AsyncStatus status) {
          then(status == AsyncStatus::Completed
                   ? asked.GetResults()
                   : UserConsentVerifierAvailability::DeviceBusy);
        });
  } catch (const winrt::hresult_error&) {
    then(UserConsentVerifierAvailability::DeviceNotPresent);
  }
}

void Answer(HWND window, UINT message, WPARAM id, bool yes) {
  ::PostMessageW(window, message, id, yes ? 1 : 0);
}

}  // namespace

void HelloIsThere(HWND window, UINT message, WPARAM id) {
  Check([=](UserConsentVerifierAvailability how) {
    Answer(window, message, id,
           how == UserConsentVerifierAvailability::Available);
  });
}

void AskHello(HWND window, UINT message, WPARAM id, const std::wstring& why) {
  Check([=](UserConsentVerifierAvailability how) {
    if (how != UserConsentVerifierAvailability::Available) {
      // Busy is not gone.
      return Answer(window, message, id,
                    how != UserConsentVerifierAvailability::DeviceBusy);
    }
    try {
      const auto verifier =
          winrt::get_activation_factory<UserConsentVerifier,
                                        IUserConsentVerifierInterop>();
      IAsyncOperation<UserConsentVerificationResult> asking{nullptr};
      const winrt::hstring words{why};
      winrt::check_hresult(verifier->RequestVerificationForWindowAsync(
          window, static_cast<HSTRING>(winrt::get_abi(words)),
          winrt::guid_of<IAsyncOperation<UserConsentVerificationResult>>(),
          winrt::put_abi(asking)));
      asking.Completed([=](const auto& asked, AsyncStatus status) {
        Answer(window, message, id,
               status == AsyncStatus::Completed &&
                   asked.GetResults() ==
                       UserConsentVerificationResult::Verified);
      });
    } catch (const winrt::hresult_error&) {
      Answer(window, message, id, false);
    }
  });
}
