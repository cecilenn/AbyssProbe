"""Build the offline Windows package from the tested loader and current Lua."""
from hashlib import sha256
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile
import re
import sys

here = Path(__file__).resolve().parent
root = here.parent
lua = (root / "AbyssProbe/Scripts/main.lua").read_bytes()
version = re.match(rb"-- AbyssProbe (\d+\.\d+\.\d+) ", lua)[1].decode()
assert f"Workbench UI {version} loaded".encode() in lua
loader = {
    "dwmapi.dll": "21fafb3e49958e2b16721d57d5c1af3efcaaae6d91a430bb6124a67e80f5fb42",
    "ue4ss/UE4SS.dll": "3843d81a8280096b0de3c750eebf15507e374c250dc551cbf07e7be7acc1e2ba",
    "ue4ss/LICENSE": "99e1d8f8b7cb68e8b2313380ae3b0c8115e39dfbc443fcf21fd67ab74ce1d57e",
    "ue4ss/UE4SS-settings.ini": "df76ee4d261b86715535c48798626674eed80cfa0f916a401e9d719cb9366563",
}
if len(sys.argv) != 2:
    raise SystemExit("Usage: python installer/build.py PATH_TO_ONECLICK_ZIP")
with ZipFile(sys.argv[1]) as bundle:
    payload = {name: bundle.read("Files/Win64/" + name) for name in loader}
for name, expected in loader.items():
    if sha256(payload[name]).hexdigest() != expected:
        raise ValueError(f"Unexpected loader file: {name}")
payload["ue4ss/Mods/AbyssProbe/Scripts/main.lua"] = lua
payload["ue4ss/Mods/AbyssProbe/enabled.txt"] = b""

def template(name):
    return (here / name).read_text(encoding="utf-8-sig").replace("@VERSION@", version)

def windows(text):
    return text.replace("\n", "\r\n").encode("utf-8-sig")

hashes = "\n".join("    '{}' = '{}'".format(k.replace("/", "\\"), sha256(v).hexdigest())
                   for k, v in payload.items())
setup = windows(template("Setup.ps1").replace("@HASHES@", hashes))
launcher = template("Launcher.cmd").replace("@SETUP_SHA@", sha256(setup).hexdigest())
entries = {}
for action in ("Install", "Uninstall"):
    entries[action + ".cmd"] = launcher.replace("@ACTION@", action).replace("\n", "\r\n").encode("ascii")
entries["使用说明.txt"] = windows(template("说明.txt"))
entries["Files/Setup.ps1"] = setup
entries.update({"Files/Win64/" + k: v for k, v in payload.items()})
(root / "dist").mkdir(exist_ok=True)
dest = root / "dist" / f"AbyssProbe-{version}-OneClick.zip"
with ZipFile(dest, "w", compression=ZIP_DEFLATED, compresslevel=6) as release:
    for name, data in entries.items():
        release.writestr(name, data)
with ZipFile(dest) as release:
    assert release.testzip() is None
    assert all(release.read(k) == v for k, v in entries.items())
print(dest, dest.stat().st_size, sha256(dest.read_bytes()).hexdigest())
