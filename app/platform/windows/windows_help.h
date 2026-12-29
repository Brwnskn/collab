// The few things the app needs from Windows itself. Nothing here knows about Flutter, so it can be tried on its own.
#pragma once
#include <windows.h>

#include <functional>
#include <optional>
#include <string>

struct Answer {
  std::optional<std::string> value;  // empty means: nothing, and nothing went wrong
  std::string problem;
};
using Reply = std::function<void(Answer)>;

// The Microsoft Store. product is the plan's Store ID, such as 9NBLGGH4R315.
// Without a Store copy of the app there is no price, and the app uses the website's payment page.
void StorePrice(std::wstring product, Reply reply);
// Opens Microsoft's own payment window over [window]. Says bought, stopped, waiting or failed.
void StoreBuy(HWND window, std::wstring product, Reply reply);
// "yes" if this Windows user already has the plan.
void StoreOwns(std::wstring product, Reply reply);
// A key that says who bought, for our server. The ticket comes from our server, and owner ties the key to the account.
void StoreKey(std::wstring ticket, std::wstring owner, Reply reply);

// Listens until the user has finished one thing, and turns it into words with Windows' own speech recognition.
void Listen(std::wstring language, Reply reply);
void StopListening();
