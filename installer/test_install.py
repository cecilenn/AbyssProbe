"""Windows integration tests. Always pass an explicit isolated game directory."""
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile
import os
import subprocess
import sys

def write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)

def game(root):
    win = root / "GCMC/Binaries/Win64"
    write(root / "GCMC.exe", b"test")
    write(win / "GCMC-Win64-Shipping.exe", b"test")
    return win

def check(package, lab):
    def run(target, action="Install", ok=True):
        assert lab in target.parents
        result = subprocess.run([os.environ["COMSPEC"], "/d", "/c", action + ".cmd", str(target)],
                                cwd=package, input=b"\r\n", timeout=20,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        if (result.returncode == 0) != ok:
            raise AssertionError(result.stdout.decode("mbcs", errors="replace"))

    data = package / "Files/Win64"
    lua = "ue4ss/Mods/AbyssProbe/Scripts/main.lua"
    ini = "ue4ss/UE4SS-settings.ini"
    proxy = "dwmapi.dll"
    files = [p.relative_to(data) for p in data.rglob("*") if p.is_file()]
    first = lab / "游戏 (A&B) [112]!"
    win = game(first)
    run(first)
    assert all((win/p).read_bytes() == (data/p).read_bytes() for p in files)
    before = (win/lua).stat().st_mtime_ns
    run(first / "GCMC.exe")
    assert (win/lua).stat().st_mtime_ns == before
    run(win, "Uninstall")
    assert all(not (win/p).exists() for p in files)
    run(first, "Uninstall")
    run(first)
    write(win / "ue4ss/Mods/Other/enabled.txt", b"keep")
    run(first, "Uninstall")
    assert (win/proxy).is_file() and not (win/lua).exists()
    print("PASS clean install, special paths, idempotency, uninstall, shared loader")

    shared = game(lab / "existing")
    for p in files:
        if "Mods" not in p.parts:
            write(shared/p, (data/p).read_bytes())
    write(shared/ini, b"[General]\r\n; customized\r\n")
    write(shared/lua, b"-- AbyssProbe 1.2.2\r\n")
    cfg = shared/"ue4ss/Mods/mods.txt"
    content = "AbyssProbe : 0 ; 中文\r\nOther : 1\r\n".encode("utf-8-sig")
    write(cfg,content)
    run(shared)
    assert cfg.read_bytes() == content.replace(b": 0",b": 1")
    assert (shared/lua).read_bytes() == (data/lua).read_bytes()
    assert (shared/ini).read_bytes().endswith(b"; customized\r\n")
    assert any(p.read_bytes().startswith(b"-- AbyssProbe 1.2.2") for p in (shared/"AbyssProbe-Backups").rglob("main.lua"))
    run(shared,"Uninstall")
    assert (shared/proxy).exists() and cfg.read_bytes()==content
    write(shared/lua,b"-- AbyssProbe 99.0.0")
    run(shared,ok=False)
    run(shared,"Uninstall",ok=False)
    assert (shared/lua).read_bytes()==b"-- AbyssProbe 99.0.0"
    print("PASS upgrade, backup, config, UTF-8 BOM, newer version protection")

    conflict = game(lab/"conflict")
    write(conflict/proxy,b"unrelated")
    run(conflict,ok=False)
    assert (conflict/proxy).read_bytes()==b"unrelated" and not (conflict/lua).exists()
    broken = game(lab/"rollback")
    write((broken/lua).parent,b"directory unavailable")
    run(broken,ok=False)
    assert all(not (broken/p).exists() for p in files)
    assert (broken/lua).parent.read_bytes()==b"directory unavailable"
    run(lab/"nonexistent",ok=False)
    corrupt = game(lab/"bad")
    write(data/lua,b"bad")
    run(corrupt,ok=False)
    assert not (corrupt/proxy).exists()
    print("PASS conflict, partial failure rollback, invalid directory, corrupted package")

if __name__ == "__main__":
    with TemporaryDirectory(prefix="AbyssProbe test ") as tmp:
        lab = Path(tmp)
        package = lab / "安装 (A&B) [112]!"
        with ZipFile(sys.argv[1]) as archive:
            archive.extractall(package)
        check(package,lab)
