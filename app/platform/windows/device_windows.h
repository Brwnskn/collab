#pragma once
#include <flutter/flutter_engine.h>
#include <windows.h>

// Lets the app's own code use what is in windows_help.h.
void RegisterDevice(flutter::FlutterEngine* engine, HWND window);
