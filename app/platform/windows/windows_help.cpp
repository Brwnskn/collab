#include "windows_help.h"

#include <shobjidl_core.h>
#include <unknwn.h>

#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Globalization.h>
#include <winrt/Windows.Media.SpeechRecognition.h>
#include <winrt/Windows.Services.Store.h>

#include <chrono>
#include <string_view>

using namespace winrt::Windows::Services::Store;
using namespace winrt::Windows::Media::SpeechRecognition;
using winrt::Windows::Globalization::Language;

namespace {

// The answer goes out once the calls into Windows are over, so a problem in the app is never taken for one of Windows'.
Answer Problem(winrt::hresult_error const& e) {
  char code[32];
  sprintf_s(code, "0x%08X", static_cast<unsigned>(e.code().value));
  return {std::nullopt, code};
}

bool Same(std::wstring_view a, std::wstring_view b) {
  return CompareStringOrdinal(a.data(), static_cast<int>(a.size()), b.data(), static_cast<int>(b.size()), TRUE) == CSTR_EQUAL;
}

std::wstring_view First(std::wstring_view tag) { return tag.substr(0, tag.find(L'-')); }

SpeechRecognizer listening{nullptr};

}  // namespace

winrt::fire_and_forget StorePriceNow(std::wstring product, Reply reply) {
  Answer answer;
  try {
    auto store = StoreContext::GetDefault();
    auto kinds = winrt::single_threaded_vector<winrt::hstring>({L"Durable"});
    auto ids = winrt::single_threaded_vector<winrt::hstring>({winrt::hstring(product)});
    auto found = co_await store.GetStoreProductsAsync(kinds, ids);
    if (FAILED(found.ExtendedError())) {
      answer = Problem(winrt::hresult_error(found.ExtendedError()));
    } else if (auto plan = found.Products().TryLookup(product)) {
      auto price = plan.Price();
      auto words = price.FormattedRecurrencePrice();
      answer.value = winrt::to_string(words.empty() ? price.FormattedPrice() : words);
    }
  } catch (winrt::hresult_error const& e) {
    answer = Problem(e);
  }
  reply(answer);
}

winrt::fire_and_forget StoreBuyNow(HWND window, std::wstring product, Reply reply) {
  Answer answer;
  try {
    auto store = StoreContext::GetDefault();
    // Without this, Windows doesn't know which window its own belongs to, and the payment fails.
    winrt::check_hresult(store.as<::IInitializeWithWindow>()->Initialize(window));
    auto sale = co_await store.RequestPurchaseAsync(product);
    switch (sale.Status()) {
      case StorePurchaseStatus::Succeeded:
      case StorePurchaseStatus::AlreadyPurchased:
        answer.value = "bought";
        break;
      case StorePurchaseStatus::NotPurchased:
        answer.value = "stopped";
        break;
      default:
        answer.value = "failed";
    }
  } catch (winrt::hresult_error const& e) {
    answer = Problem(e);
  }
  reply(answer);
}

winrt::fire_and_forget StoreOwnsNow(std::wstring product, Reply reply) {
  Answer answer;
  try {
    auto license = co_await StoreContext::GetDefault().GetAppLicenseAsync();
    if (license) {
      for (auto const& one : license.AddOnLicenses()) {
        // The names look like "9NBLGGH4R315/0010".
        std::wstring_view name = one.Key();
        if (one.Value().IsActive() && Same(name.substr(0, name.find(L'/')), product)) answer.value = "yes";
      }
    }
  } catch (winrt::hresult_error const& e) {
    answer = Problem(e);
  }
  reply(answer);
}

winrt::fire_and_forget StoreKeyNow(std::wstring ticket, std::wstring owner, Reply reply) {
  Answer answer;
  try {
    auto key = co_await StoreContext::GetDefault().GetCustomerPurchaseIdAsync(ticket, owner);
    if (!key.empty()) answer.value = winrt::to_string(key);
  } catch (winrt::hresult_error const& e) {
    answer = Problem(e);
  }
  reply(answer);
}

winrt::fire_and_forget ListenNow(std::wstring language, Reply reply) {
  Answer answer;
  try {
    // The user's own kind of a language comes first, then any other kind of it.
    Language best{nullptr};
    for (auto const& one : SpeechRecognizer::SupportedTopicLanguages()) {
      if (Same(one.LanguageTag(), language)) {
        best = one;
        break;
      }
      if (!best && Same(First(one.LanguageTag()), First(language))) best = one;
    }
    if (!best) {
      answer.problem = "no_language";
    } else {
      SpeechRecognizer ear{best};
      listening = ear;
      ear.Constraints().Append(SpeechRecognitionTopicConstraint(SpeechRecognitionScenario::Dictation, L"talk"));
      ear.Timeouts().InitialSilenceTimeout(std::chrono::seconds(8));
      ear.Timeouts().EndSilenceTimeout(std::chrono::milliseconds(1500));
      auto ready = co_await ear.CompileConstraintsAsync();
      if (ready.Status() != SpeechRecognitionResultStatus::Success) {
        answer.problem = "not_ready";
      } else if (listening == ear) {  // not ended in the meantime
        auto heard = co_await ear.RecognizeAsync();
        switch (heard.Status()) {
          case SpeechRecognitionResultStatus::Success:
            if (listening == ear && !heard.Text().empty()) answer.value = winrt::to_string(heard.Text());
            break;
          case SpeechRecognitionResultStatus::TimeoutExceeded:
          case SpeechRecognitionResultStatus::UserCanceled:
          case SpeechRecognitionResultStatus::PauseLimitExceeded:
            break;  // nothing was said
          default:
            answer.problem = "no_microphone";
        }
      }
      if (listening == ear) listening = nullptr;
    }
  } catch (winrt::hresult_error const& e) {
    // Among others 0x80045509: speech recognition is turned off in the settings of Windows.
    listening = nullptr;
    answer = Problem(e);
  }
  reply(answer);
}

void StorePrice(std::wstring product, Reply reply) { StorePriceNow(std::move(product), std::move(reply)); }
void StoreBuy(HWND window, std::wstring product, Reply reply) { StoreBuyNow(window, std::move(product), std::move(reply)); }
void StoreOwns(std::wstring product, Reply reply) { StoreOwnsNow(std::move(product), std::move(reply)); }
void StoreKey(std::wstring ticket, std::wstring owner, Reply reply) { StoreKeyNow(std::move(ticket), std::move(owner), std::move(reply)); }
void Listen(std::wstring language, Reply reply) { ListenNow(std::move(language), std::move(reply)); }

void StopListening() {
  auto ear = listening;
  listening = nullptr;
  if (!ear) return;
  try {
    ear.StopRecognitionAsync();
  } catch (winrt::hresult_error const&) {
    // It had already ended.
  }
}
