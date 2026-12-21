"""Build the Chrome Web Store files in dist/:

  easyeda2altium-<version>.zip             the extension, upload this as the package
  easyeda2altium-<version>-upload-kit.zip  extension zip + icon, screenshots, promo tile,
                                           listing text, privacy policy and a checklist

Usage: python store/package.py
"""

import json
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
EXT = ROOT / "extension"
STORE = ROOT / "store"
IMAGES = STORE / "images"
DIST = ROOT / "dist"


def check(manifest):
    errors = []
    if len(manifest["name"]) > 75:
        errors.append("name is longer than 75 characters")
    if len(manifest["description"]) > 132:
        errors.append("description is longer than 132 characters")
    for path in manifest["icons"].values():
        if not (EXT / path).is_file():
            errors.append(f"missing icon {path}")
    for f in ["background.js", "content.js", "popup.html", "popup.js", "popup.css"]:
        if not (EXT / f).is_file():
            errors.append(f"missing {f}")
    for f in ["LISTING.md", "PRIVACY.md", "UPLOAD.md", "images/store-icon-128.png",
              "images/promo-small.png"]:
        if not (STORE / f).is_file():
            errors.append(f"missing store/{f}")
    if not sorted(IMAGES.glob("screenshot-*.png")):
        errors.append("no store/images/screenshot-*.png")
    if errors:
        sys.exit("Not packaged:\n  " + "\n  ".join(errors))


def build_extension(manifest):
    files = sorted(p for p in EXT.rglob("*")
                   if p.is_file() and not p.name.startswith(".") and p.suffix not in (".zip", ".pem"))
    out = DIST / f"{manifest['name']}-{manifest['version']}.zip"
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        for p in files:
            z.write(p, p.relative_to(EXT).as_posix())  # manifest.json at the zip root
    return out, len(files)


def build_kit(manifest, ext_zip):
    name = f"{manifest['name']}-{manifest['version']}-upload-kit"
    out = DIST / f"{name}.zip"
    entries = [
        (STORE / "UPLOAD.md", "UPLOAD.md"),
        (STORE / "LISTING.md", "LISTING.md"),
        (STORE / "PRIVACY.md", "PRIVACY.md"),
        (ext_zip, f"1-extension/{ext_zip.name}"),
        (IMAGES / "store-icon-128.png", "2-store-icon/store-icon-128.png"),
        *[(p, f"3-screenshots/{p.name}") for p in sorted(IMAGES.glob("screenshot-*.png"))],
        (IMAGES / "promo-small.png", "4-promo/promo-small.png"),
    ]
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        for src, arc in entries:
            z.write(src, f"{name}/{arc}")
    return out, len(entries)


def main():
    manifest = json.loads((EXT / "manifest.json").read_text(encoding="utf-8"))
    check(manifest)
    DIST.mkdir(exist_ok=True)
    ext_zip, n = build_extension(manifest)
    print(f"{ext_zip.relative_to(ROOT)}  ({n} files, {ext_zip.stat().st_size // 1024} KB)")
    kit, n = build_kit(manifest, ext_zip)
    print(f"{kit.relative_to(ROOT)}  ({n} files, {kit.stat().st_size // 1024} KB)")


if __name__ == "__main__":
    main()
