"""Makes the Windows project. Run it from the app folder. It is made fresh for every build, so nothing in app/windows is kept."""
import pathlib, shutil, subprocess

subprocess.run(['flutter', 'create', '--platforms=windows', '--project-name', 'collabrater', '.'], check=True, shell=shutil.which('flutter') is None or __import__('os').name == 'nt')

runner = pathlib.Path('windows/runner')


def change(file, old, new):
    path = runner / file
    text = path.read_text(encoding='utf-8')
    assert text.count(old) == 1, (file, old)
    path.write_text(text.replace(old, new), encoding='utf-8')


change('main.cpp', 'window.Create(L"collabrater"', 'window.Create(L"CollabRater"')
shutil.copy('assets/app_icon.ico', runner / 'resources/app_icon.ico')

# The Microsoft Store's payment window and listening.
for name in ('windows_help.h', 'windows_help.cpp', 'device_windows.h', 'device_windows.cpp'):
    shutil.copy(pathlib.Path('platform/windows') / name, runner / name)
change('flutter_window.cpp', '#include "flutter/generated_plugin_registrant.h"', '#include "device_windows.h"\n#include "flutter/generated_plugin_registrant.h"')
change('flutter_window.cpp', '  RegisterPlugins(flutter_controller_->engine());\n', '  RegisterPlugins(flutter_controller_->engine());\n  RegisterDevice(flutter_controller_->engine(), GetHandle());\n')
with (runner / 'CMakeLists.txt').open('a', encoding='utf-8') as file:
    file.write('''
# Windows' newer parts need a newer C++ than the rest of the app.
add_library(collabrater_device STATIC "windows_help.cpp" "device_windows.cpp")
target_compile_features(collabrater_device PUBLIC cxx_std_20)
target_compile_options(collabrater_device PRIVATE /W4 /EHsc)
target_compile_definitions(collabrater_device PRIVATE NOMINMAX)
target_link_libraries(collabrater_device PUBLIC flutter flutter_wrapper_app windowsapp)
target_link_libraries(${BINARY_NAME} PRIVATE collabrater_device)
''')
