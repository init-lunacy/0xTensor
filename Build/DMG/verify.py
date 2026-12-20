#!/usr/bin/env python3
"""Mount read-only and validate the delivered Finder layout, icons and signature."""
import hashlib
import json
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
from ds_store import DSStore

image = Path(sys.argv[1]).resolve()
with tempfile.TemporaryDirectory(prefix="0xtensor-dmg-check-") as scratch:
    mount = Path(scratch).resolve() / "volume"
    result = subprocess.check_output(["hdiutil", "attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", str(mount), "-plist", str(image)])
    try:
        assert (mount / "Applications").is_symlink()
        assert (mount / "Applications").readlink() == Path("/Applications")
        assert (mount / ".VolumeIcon.icns").stat().st_size > 0
        app = mount / "0xTensor.app"
        assert plistlib.loads((app / "Contents/Info.plist").read_bytes())["MaxPlusPortable"] is True
        subprocess.run(["codesign", "--verify", "--deep", "--strict", str(app)], check=True)
        llama = app / "Contents/Frameworks/llama"
        if llama.is_dir():
            assert all(p.is_file() and not p.is_symlink() for p in llama.iterdir())
            manifest = json.loads((app / "Contents/Resources/Llama.json").read_text())
            assert manifest == {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in llama.iterdir()}
        with DSStore.open(str(mount / ".DS_Store"), "r") as store:
            positions = {name: store[name]["Iloc"] for name in ("0xTensor.app", "Applications")}
            assert positions == {"0xTensor.app": (220, 316), "Applications": (580, 316)}, positions
            window = store["."]["bwsp"]
            icons = store["."]["icvp"]
            assert window["WindowBounds"] == "{{160, 120}, {800, 520}}", window
            assert not any(window[key] for key in ("ShowToolbar", "ShowSidebar", "ShowStatusBar", "ShowPathbar", "ShowTabView"))
            assert icons["backgroundType"] == 2 and icons["iconSize"] == 112
            assert icons["arrangeBy"] == "none"
        info = subprocess.check_output(["tiffutil", "-info", str(mount / ".background.tiff")], stderr=subprocess.STDOUT, text=True)
        assert "800" in info and "1600" in info and "1040" in info, info
        visible = sorted(p.name for p in mount.iterdir() if not p.name.startswith("."))
        assert visible == ["0xTensor.app", "Applications"], visible
        print(json.dumps({"visible_items": visible, "icon_locations": positions,
                          "window": window, "retina_tiff": info.strip(), "signature": "verified"}, indent=2))
    finally:
        subprocess.run(["hdiutil", "detach", str(mount)], check=True, stdout=sys.stderr)
