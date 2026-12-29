"""Packages each add-on as its own zip for a GitHub release.

    python .github/package_addons.py v1.0

Writes to dist/:
  <id>.zip        one add-on, laid out as addons/<id>/ (plus addons/dev_state/
                  for the add-ons that need it), ready to unzip into a project
  all-addons.zip  every add-on
and docs/addons.json, which the showcase page reads for versions, sizes and
the file lists its "Download selected" button fetches.

Only files git tracks are packaged, so a zip matches what's in the repo at
that tag.
"""

import configparser
import json
import subprocess
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DIST = ROOT / "dist"
MANIFEST = ROOT / "docs" / "addons.json"

# Add-ons that need another one to work (keep in step with dev_tools.ps1).
NEEDS = {
    "bug_report": ["dev_state"],
    "play_here": ["dev_state"],
    "hand_tests": ["dev_state"],
    "input_replay": ["dev_state"],
}

# A fixed timestamp, so the same files always give the same zip.
STAMP = (2026, 1, 1, 0, 0, 0)


def tracked(addon: str) -> list[str]:
    out = subprocess.run(
        ["git", "ls-files", "-z", f"addons/{addon}"],
        cwd=ROOT, check=True, capture_output=True,
    ).stdout.decode()
    return sorted(p for p in out.split("\0") if p)


def plugin_info(addon: str) -> tuple[str, str]:
    cfg = configparser.ConfigParser(interpolation=None)
    cfg.read(ROOT / "addons" / addon / "plugin.cfg", encoding="utf-8")
    sec = cfg["plugin"]
    return sec.get("name", addon).strip('"'), sec.get("version", "").strip('"')


def write_zip(path: Path, files: list[str]) -> int:
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for f in files:
            info = zipfile.ZipInfo(f, STAMP)
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = 0o644 << 16
            z.writestr(info, (ROOT / f).read_bytes())
    return path.stat().st_size


def main() -> None:
    if len(sys.argv) != 2 or not sys.argv[1].startswith("v"):
        sys.exit("usage: package_addons.py v<version>, e.g. v1.0")
    tag = sys.argv[1]

    DIST.mkdir(exist_ok=True)
    (DIST / ".gdignore").touch()  # keeps Godot (and Asset Audit) out of it
    for old in DIST.glob("*.zip"):
        old.unlink()

    ids = sorted(p.parent.name for p in (ROOT / "addons").glob("*/plugin.cfg"))
    addons, everything = [], []
    for addon in ids:
        own = tracked(addon)
        needs = NEEDS.get(addon, [])
        files = own + [f for n in needs for f in tracked(n)]
        size = write_zip(DIST / f"{addon}.zip", files)
        name, version = plugin_info(addon)
        addons.append({"id": addon, "name": name, "version": version,
                       "needs": needs, "size": size, "files": own})
        everything += own
        print(f"{addon}.zip  {size:>9,} bytes  {len(files)} files")

    all_size = write_zip(DIST / "all-addons.zip", sorted(everything))
    print(f"all-addons.zip  {all_size:>9,} bytes")

    manifest = {"tag": tag, "version": tag[1:], "all": {"size": all_size}, "addons": addons}
    MANIFEST.write_text(json.dumps(manifest, indent=1) + "\n", encoding="utf-8")
    print(f"wrote {MANIFEST.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
