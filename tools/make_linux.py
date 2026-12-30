"""Makes the Linux project, and packs a finished build for people to install. Run it from the app folder.
  make_linux.py project   makes app/linux fresh
  make_linux.py pack      turns the release build into one .deb file
STORE_BUILD=1 leaves out ".test" from the app's permanent name."""
import os, pathlib, re, shutil, subprocess, sys

test = not os.environ.get('STORE_BUILD')
name = 'com.bsquared.collabrater' + ('.test' if test else '')


def swap(file, old, new):
    path = pathlib.Path(file)
    text = path.read_text()
    assert text.count(old) == 1, (file, old)
    path.write_text(text.replace(old, new))


def project():
    import open_fonts
    subprocess.run(['flutter', 'create', '--platforms=linux', '--org', 'com.bsquared', '--project-name', 'collabrater', '.'], check=True)
    swap('linux/CMakeLists.txt', 'set(APPLICATION_ID "com.bsquared.collabrater")', f'set(APPLICATION_ID "{name}")')
    swap('linux/runner/my_application.cc', 'gtk_window_set_title(window, "collabrater");',
         'gtk_window_set_title(window, "CollabRater");\n  gtk_window_set_icon_name(window, APPLICATION_ID);')
    # Flutter's engine brings its own handler for C++ errors, which clashes with the system's and closes the app
    # on any error in a plugin, such as "no password storage". Naming the system's first makes everything use it.
    swap('linux/runner/CMakeLists.txt', 'target_link_libraries(${BINARY_NAME} PRIVATE flutter)',
         'target_link_options(${BINARY_NAME} PRIVATE "LINKER:--push-state,--no-as-needed" -lgcc_s "LINKER:--pop-state")\n'
         'target_link_libraries(${BINARY_NAME} PRIVATE flutter)')
    open_fonts.add()


def pack():
    from PIL import Image
    package = 'collabrater' + ('-test' if test else '')
    version = re.search(r'^version: ([\d.]+)', pathlib.Path('pubspec.yaml').read_text(), re.M)[1]
    needs = re.findall(r'NEEDED.*\[(.+?)\]', subprocess.run(
        ['readelf', '-d', 'build/linux/x64/release/bundle/collabrater'], check=True, capture_output=True, text=True).stdout)
    assert needs[0].startswith('libgcc_s'), needs
    root = pathlib.Path('build/deb')
    shutil.rmtree(root, ignore_errors=True)
    shutil.copytree('build/linux/x64/release/bundle', root / 'opt' / package)
    menu = root / 'usr/share/applications'
    menu.mkdir(parents=True)
    (menu / f'{name}.desktop').write_text(f'''[Desktop Entry]
Type=Application
Name=CollabRater{' (test copy)' if test else ''}
Exec=/opt/{package}/collabrater
Icon={name}
StartupWMClass={name}
Categories=Office;
Terminal=false
''')
    icon = Image.open('platform/apple/icon.png')
    for size in (48, 128, 256, 512):
        place = root / f'usr/share/icons/hicolor/{size}x{size}/apps'
        place.mkdir(parents=True)
        icon.resize((size, size), Image.LANCZOS).save(place / f'{name}.png')
    (root / 'DEBIAN').mkdir()
    # "t64" is what newer systems call the same part.
    (root / 'DEBIAN/control').write_text(f'''Package: {package}
Version: {version}+{os.environ.get('GITHUB_RUN_NUMBER', '0')}
Architecture: amd64
Maintainer: B² <noreply@collabrater.com>
Depends: libc6 (>= 2.35), libstdc++6, libgtk-3-0t64 | libgtk-3-0, libsecret-1-0, libegl1, libgles2, libgl1
Recommends: alsa-utils, speech-dispatcher, gnome-keyring | kwalletmanager
Section: utils
Priority: optional
Description: CollabRater, where your AIs work together
''')
    subprocess.run(['chmod', '-R', 'u+rwX,go+rX,go-w', str(root)], check=True)
    out = pathlib.Path('build') / ('CollabRater-Linux-test-copy.deb' if test else 'CollabRater-Linux.deb')
    subprocess.run(['dpkg-deb', '--root-owner-group', '--build', str(root), str(out)], check=True)


{'project': project, 'pack': pack}[sys.argv[1]]()
