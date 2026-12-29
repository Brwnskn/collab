#include "device_windows.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <memory>

#include "windows_help.h"

using flutter::EncodableMap;
using flutter::EncodableValue;

namespace {

std::unique_ptr<flutter::MethodChannel<EncodableValue>> channel;

std::wstring Text(EncodableValue const* all, char const* name) {
  auto map = all ? std::get_if<EncodableMap>(all) : nullptr;
  if (!map) return L"";
  auto at = map->find(EncodableValue(name));
  auto text = at == map->end() ? nullptr : std::get_if<std::string>(&at->second);
  if (!text || text->empty()) return L"";
  auto size = MultiByteToWideChar(CP_UTF8, 0, text->data(), static_cast<int>(text->size()), nullptr, 0);
  std::wstring wide(size, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, text->data(), static_cast<int>(text->size()), wide.data(), size);
  return wide;
}

}  // namespace

void RegisterDevice(flutter::FlutterEngine* engine, HWND window) {
  channel = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      engine->messenger(), "collabrater/device", &flutter::StandardMethodCodec::GetInstance());
  channel->SetMethodCallHandler([window](auto const& call, auto result) {
    std::shared_ptr<flutter::MethodResult<EncodableValue>> back = std::move(result);
    // The window's thread asks, and Windows brings the answer back to that same thread.
    Reply reply = [back](Answer a) {
      if (!a.problem.empty()) {
        back->Error(a.problem);
      } else {
        back->Success(a.value ? EncodableValue(*a.value) : EncodableValue());
      }
    };
    auto const& name = call.method_name();
    auto const* all = call.arguments();
    if (name == "storePrice") {
      StorePrice(Text(all, "product"), reply);
    } else if (name == "storeBuy") {
      StoreBuy(window, Text(all, "product"), reply);
    } else if (name == "storeOwns") {
      StoreOwns(Text(all, "product"), reply);
    } else if (name == "storeKey") {
      StoreKey(Text(all, "ticket"), Text(all, "owner"), reply);
    } else if (name == "listen") {
      Listen(Text(all, "language"), reply);
    } else if (name == "stopListening") {
      StopListening();
      back->Success();
    } else {
      back->NotImplemented();
    }
  });
}
