"""Writes small copies of the test pictures into the log, so they can be looked at without downloading them."""
import base64, importlib, io, pathlib, subprocess, sys

try:
    from PIL import Image
except ImportError:
    subprocess.run([sys.executable, '-m', 'pip', 'install', '-q', '--break-system-packages', 'pillow'], check=True)
    importlib.invalidate_caches()
    import site
    sys.path.append(site.getusersitepackages())
    from PIL import Image

folder = pathlib.Path(sys.argv[1])
for file in sorted(folder.glob('*.png')):
    try:
        small = Image.open(file).convert('RGB')
        small.thumbnail((420, 900))
        out = io.BytesIO()
        small.save(out, 'JPEG', quality=60)
        print(f'PICTURE {folder.name}-{file.stem} {base64.b64encode(out.getvalue()).decode()}')
    except Exception as problem:
        print(f'No picture {file.name}: {problem}')
