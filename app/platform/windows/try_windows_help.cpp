// Run on GitHub's own Windows, which has no Store account, no Store copy of the app and no microphone.
// Every call must come back with an answer there, and none may crash.
#include <winrt/base.h>

#include <cstdio>

#include "windows_help.h"

int main() {
  winrt::init_apartment();
  auto done = CreateEventW(nullptr, FALSE, FALSE, nullptr);
  bool good = true;
  auto look = [&](char const* what, auto ask, bool nothing) {
    ask([&, what](Answer a) {
      printf("%s: value=%s problem=%s\n", what, a.value ? a.value->c_str() : "-", a.problem.c_str());
      if (nothing && a.value) good = false;
      SetEvent(done);
    });
    if (WaitForSingleObject(done, 60000) != WAIT_OBJECT_0) {
      printf("%s: NO ANSWER\n", what);
      good = false;
    }
  };
  look("price", [](Reply r) { StorePrice(L"9NBLGGH4R315", r); }, true);
  look("owns", [](Reply r) { StoreOwns(L"9NBLGGH4R315", r); }, true);
  look("key", [](Reply r) { StoreKey(L"not-a-ticket", L"owner", r); }, true);
  look("listen, English", [](Reply r) { Listen(L"en-US", r); }, true);
  look("listen, a language that does not exist", [](Reply r) { Listen(L"qq-QQ", r); }, true);
  StopListening();
  return good ? 0 : 1;
}
