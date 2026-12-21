"""Build the Chrome Web Store zip: dist/easyeda2altium-<version>.zip

Usage: python store/package.py
"""

import json
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
EXT = ROOT / "extension"
DIST = ROOT / "dist"


def main():
    manifest = json.loads((EXT / "manifest.json").read_text(encoding="utf-8"))
    errors = []
    if len(manifest["name"]) > 75:
        errors.append("name is longer than 75 characters")
    if len(manifest["description"]) > 132:
        errors.append("description is longer than 132 characters")
    for size, path in manifest["icons"].items():
        if not (EXT / path).is_file():
            errors.append(f"missing icon {path}")
    for f in ["background.js", "content.js", "popup.html", "popup.js", "popup.css"]:
        if not (EXT / f).is_file():
            errors.append(f"missing {f}")
    if errors:
        sys.exit("Not packaged:\n  " + "\n  ".join(errors))

    files = sorted(p for p in EXT.rglob("*")
                   if p.is_file() and not p.name.startswith(".") and p.suffix not in (".zip", ".pem"))
    DIST.mkdir(exist_ok=True)
    out = DIST / f"{manifest['name']}-{manifest['version']}.zip"
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        for p in files:
            z.write(p, p.relative_to(EXT).as_posix())  # manifest.json at the zip root
    print(f"{out.relative_to(ROOT)}  ({len(files)} files, {out.stat().st_size // 1024} KB)")


if __name__ == "__main__":
    main()
