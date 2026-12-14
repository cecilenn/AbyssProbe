# Windows PowerShell 5.1. The CMD passes arguments as data, not command text.
param([ValidateSet('Install','Uninstall')][string]$Action,
      [string]$Package, [string]$Target, [switch]$Check)
$ErrorActionPreference = 'Stop'
$version = '@VERSION@'
$hashes = [ordered]@{
@HASHES@
}
$exe = 'GCMC-Win64-Shipping.exe'
$suffix = 'GCMC\Binaries\Win64'
$proxy = 'dwmapi.dll'
$engine = 'ue4ss\UE4SS.dll'
$ini = 'ue4ss\UE4SS-settings.ini'
$license = 'ue4ss\LICENSE'
$loader = @($license, $ini, $engine, $proxy)
$mod = 'ue4ss\Mods\AbyssProbe'
$main = "$mod\Scripts\main.lua"
$enabled = "$mod\enabled.txt"
$list = 'ue4ss\Mods\mods.txt'
$backups = 'AbyssProbe-Backups'
$owned = "$backups\loader-30afe5ff.txt"
$changedList = "$backups\enabled-by-installer.txt"
$ascii = [Text.Encoding]::ASCII

function Get-GameDir([string]$hint) {
    if (!$hint) { return }
    $hint = $hint.Trim().Trim('"')
    if (![IO.Path]::IsPathRooted($hint)) { return }
    $dir = [IO.Path]::GetFullPath($hint)
    if ([IO.File]::Exists($dir)) { $dir = [IO.Path]::GetDirectoryName($dir) }
    if ([IO.File]::Exists("$dir\$suffix\$exe")) { $dir = "$dir\$suffix" }
    $dir = [IO.Path]::GetFullPath($dir).TrimEnd('\')
    if (!$dir.EndsWith("\$suffix", [StringComparison]::OrdinalIgnoreCase)) { return }
    $root = $dir.Substring(0, $dir.Length - $suffix.Length - 1)
    if ([IO.File]::Exists("$dir\$exe") -and [IO.File]::Exists("$root\GCMC.exe")) { $dir }
}

function Find-SteamGame {
    # Prefer Steam's own registration. Avoid scanning disks and offline network shares.
    foreach ($prefix in @('HKLM:\SOFTWARE','HKLM:\SOFTWARE\WOW6432Node')) {
        $key = "$prefix\Microsoft\Windows\CurrentVersion\Uninstall\Steam App 3797790"
        $path = Get-ItemPropertyValue -LiteralPath $key -Name InstallLocation -ErrorAction SilentlyContinue
        $found = Get-GameDir $path
        if ($found) { return $found }
    }
    $roots = @(
        Get-ItemPropertyValue -LiteralPath 'HKCU:\Software\Valve\Steam' -Name SteamPath -ErrorAction SilentlyContinue
        Get-ItemPropertyValue -LiteralPath 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam' -Name InstallPath -ErrorAction SilentlyContinue
        Get-ItemPropertyValue -LiteralPath 'HKLM:\SOFTWARE\Valve\Steam' -Name InstallPath -ErrorAction SilentlyContinue
    )
    foreach ($steam in ($roots | Select-Object -Unique)) {
        $libraries = @($steam)
        $vdf = "$steam\steamapps\libraryfolders.vdf"
        if ([IO.File]::Exists($vdf)) {
            foreach ($line in [IO.File]::ReadAllLines($vdf)) {
                if ($line -match '^\s*"(?:path|\d+)"\s+"([A-Za-z]:[\\/][^"]+)"') {
                    $libraries += $Matches[1].Replace('\\','\')
                }
            }
        }
        foreach ($lib in ($libraries | Select-Object -Unique)) {
            $manifest = "$lib\steamapps\appmanifest_3797790.acf"
            if (![IO.File]::Exists($manifest)) { continue }
            $name = 'Abyssal Lapidary'
            if ([IO.File]::ReadAllText($manifest) -match '"installdir"\s+"([^"\\/:]+)"') { $name = $Matches[1] }
            $found = Get-GameDir "$lib\steamapps\common\$name"
            if ($found) { return $found }
        }
    }
}

function Assert-GameClosed {
    if (Get-Process -Name 'GCMC-Win64-Shipping','GCMC' -ErrorAction SilentlyContinue) {
        throw '请先保存并完全退出《地渊珠宝匠》，再双击运行。'
    }
}

function Get-Sum([string]$file) {
    if (![IO.File]::Exists($file)) { return '' }
    $sha = [Security.Cryptography.SHA256]::Create()
    $stream = [IO.File]::OpenRead($file)
    try { [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-','') }
    finally { $stream.Dispose(); $sha.Dispose() }
}

function Assert-PathSafe([string]$dir, [string]$name) {
    foreach ($part in $name.Split('\')) {
        $dir = [IO.Path]::Combine($dir, $part)
        $item = Get-Item -LiteralPath $dir -Force -ErrorAction SilentlyContinue
        if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "存在链接，未改动。请检查 $dir"
        }
    }
    if ([IO.Directory]::Exists($dir)) { throw "文件名与已有文件夹冲突。$dir" }
}

function New-Parent([string]$file) {
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($file))
}

# Only a known set of files may be touched. Stage and verify on the same drive.
function Add-Change([string]$name, [byte[]]$bytes, [switch]$Remove) {
    $before = Get-Sum "$win\$name"
    if ($Remove -and !$before) { return }
    $after = ''
    if (!$Remove) {
        $sha = [Security.Cryptography.SHA256]::Create()
        try { $after = [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','') }
        finally { $sha.Dispose() }
        if ($hashes.Contains($name) -and $after -ne $hashes[$name]) {
            throw "安装期间源文件发生变化。$name"
        }
        if ($before -eq $after) { return }
    }
    $changes.Add([pscustomobject]@{ Name=$name; Old=$before; New=$after; Data=$bytes })
}

function Add-Payload([string]$name) {
    $bytes = [IO.File]::ReadAllBytes("$Package\Win64\$name")
    Add-Change $name $bytes
}

function Save-Changes {
    if (!$changes.Count) { return }
    $stamp = (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0,6)
    $folder = "$win\$backups\$stamp"
    $done = [Collections.Generic.Stack[object]]::new()
    try {
        foreach ($c in $changes) {
            if (!$c.New) { continue }
            $stage = "$folder\new\$($c.Name)"
            New-Parent $stage
            [IO.File]::WriteAllBytes($stage, $c.Data)
            if ((Get-Sum $stage) -ne $c.New) { throw "写入校验失败。$stage" }
        }
        Assert-GameClosed
        foreach ($c in $changes) {
            $name = $c.Name
            $live = "$win\$name"
            $save = "$folder\old\$name"
            $stage = "$folder\new\$name"
            Assert-PathSafe $win $name
            if ((Get-Sum $live) -ne $c.Old) { throw "操作期间文件发生变化。$live" }
            if ($c.Old) { New-Parent $save }
            if (!$c.New) { [IO.File]::Move($live,$save) }
            elseif ($c.Old) { [IO.File]::Replace($stage,$live,$save) }
            else { New-Parent $live; [IO.File]::Move($stage,$live) }
            $done.Push($c)
            if ((Get-Sum $live) -ne $c.New -or ($c.Old -and (Get-Sum $save) -ne $c.Old)) {
                throw "校验失败。$live"
            }
        }
        if ([IO.Directory]::Exists("$folder\old")) { Write-Host "原文件已备份到 $folder\old" }
    } catch {
        $why = $_.Exception.Message
        while ($done.Count) {
            $c = $done.Pop()
            $live = "$win\$($c.Name)"
            $save = "$folder\old\$($c.Name)"
            try {
                if ((Get-Sum $live) -ne $c.New) { throw '文件已变化' }
                if ($c.New) { [IO.File]::Move($live, "$folder\new\$($c.Name)") }
                if ($c.Old) { [IO.File]::Move($save,$live) }
            } catch { Write-Host "请手动核对 $live 和备份 $folder" -ForegroundColor Red }
        }
        throw $why
    }
}

try {
    Write-Host "AbyssProbe $version   |   地渊珠宝匠工作台助手" -ForegroundColor Cyan
    if ($Target -eq '--check') { $Check = $true; $Target = '' }
    if (!$Check) { Assert-GameClosed }
    if (!$Target) {
        $Target = Find-SteamGame
        if (!$Target -and !$Check) { $Target = Read-Host '未找到游戏。请把游戏根目录拖到这里，再按回车' }
    }
    $win = Get-GameDir $Target
    if (!$win) { throw '未找到正确的游戏目录。请把包含 GCMC.exe 的文件夹拖到对应的 CMD 上。' }
    Write-Host "游戏目录  $win"
    $changes = [Collections.Generic.List[object]]::new()
    $install = $Action -eq 'Install'
    foreach ($name in @($hashes.Keys) + @($list,$owned,$changedList)) {
        Assert-PathSafe $win $name
        if ($install -and $hashes.Contains($name)) {
            Assert-PathSafe "$Package\Win64" $name
            if ((Get-Sum "$Package\Win64\$name") -ne $hashes[$name]) {
                throw "安装包不完整或文件校验失败。请重新完整解压。$name"
            }
        }
    }
    $engineHash = Get-Sum "$win\$engine"
    $proxyHash = Get-Sum "$win\$proxy"
    $ours = [IO.File]::Exists("$win\$owned") -and [IO.File]::ReadAllText("$win\$owned") -eq 'AbyssProbe 30afe5ff'
    if ($install) {
        if ([IO.File]::Exists("$win\$main")) {
            $reader = [IO.File]::OpenText("$win\$main")
            try { $header = $reader.ReadLine() } finally { $reader.Dispose() }
            if ($header -match '^-- AbyssProbe (\d+\.\d+\.\d+)' -and [version]$Matches[1] -gt [version]$version) {
                throw "已有更新版本 $($Matches[1])，已取消降级。"
            }
        }
        if ($engineHash -or $proxyHash) {
            if ($engineHash -ne $hashes[$engine] -or $proxyHash -ne $hashes[$proxy]) {
                throw '已有其他版本的加载器或同名 DLL。为保留原配置，已停止。使用兼容 UE4SS 的玩家可改用纯脚本包。'
            }
            Write-Host '检测到配套 UE4SS，保留现有加载器和设置。'
        } else {
            foreach ($conflict in @('UE4SS.dll','version.dll','winmm.dll','xinput1_3.dll','dxgi.dll','override.txt',$ini,$license)) {
                if (Test-Path -LiteralPath "$win\$conflict") { throw "检测到已有文件 $conflict，请先确认加载器兼容性。未覆盖任何文件。" }
            }
            Write-Host '首次安装，将一并安装 UE4SS 4.0.0。'
            foreach ($name in $loader) { Add-Payload $name }
            Add-Change $owned ($ascii.GetBytes('AbyssProbe 30afe5ff'))
        }
        if ([IO.File]::Exists("$win\$ini") -and [IO.File]::ReadAllText("$win\$ini") -match '(?im)^\s*(ModsFolderPath|ControllingModsTxt)\s*=[ \t]*[^ \t\r\n;]') {
            throw '检测到自定义 Mods 路径或列表。请按原配置使用纯脚本包。'
        }
        Add-Payload $main
        if (![IO.File]::Exists("$win\$enabled")) { Add-Payload $enabled }
    } else {
        if ([IO.File]::Exists("$win\$main") -and (Get-Sum "$win\$main") -ne $hashes[$main]) {
            throw '现有脚本与本包不同。请使用对应版本卸载，以免影响更新或本地修改。'
        }
        Add-Change $main -Remove
        Add-Change $enabled -Remove
    }
    # Edit just the explicit on/off digit. Latin-1 preserves every other byte.
    if ([IO.File]::Exists("$win\$list")) {
        $encoding = [Text.Encoding]::GetEncoding(28591)
        $content = $encoding.GetString([IO.File]::ReadAllBytes("$win\$list"))
        if ($content.Contains([char]0)) { throw '请先检查 mods.txt 编码，建议使用 UTF-8。' }
        $entries = [regex]::Matches($content,'(?im)^(?:\xEF\xBB\xBF)?[ \t]*AbyssProbe[ \t]*:[ \t]*([01])(?=[ \t;\r\n#]|$)')
        if ($entries.Count -gt 1) { throw 'mods.txt 里有重复的 AbyssProbe 条目。请先保留一条。' }
        if ($entries.Count -eq 1) {
            $flag = $entries[0].Groups[1]
            if ($install -and $flag.Value -eq '0') {
                Add-Change $list ($encoding.GetBytes($content.Remove($flag.Index,1).Insert($flag.Index,'1')))
                Add-Change $changedList ($ascii.GetBytes('0'))
            } elseif (!$install -and $flag.Value -eq '1' -and [IO.File]::Exists("$win\$changedList")) {
                Add-Change $list ($encoding.GetBytes($content.Remove($flag.Index,1).Insert($flag.Index,'0')))
            }
        }
    }
    if (!$install) {
        Add-Change $changedList -Remove
        if ($ours) {
            $shared = [IO.File]::Exists("$win\$list")
            if ([IO.Directory]::Exists("$win\ue4ss\Mods")) {
                foreach ($item in Get-ChildItem -LiteralPath "$win\ue4ss\Mods" -Force) {
                    if ($item.Name -ne 'AbyssProbe') { $shared = $true }
                }
            }
            foreach ($name in $loader) {
                if ((Get-Sum "$win\$name") -ne $hashes[$name]) { $shared = $true }
            }
            if (!$shared) {
                foreach ($name in $loader) { Add-Change $name -Remove }
                Add-Change $owned -Remove
                Write-Host '将一并移走本包安装且未改动的独立加载器。'
            } else { Write-Host '检测到其他 Mod 或配置变化，保留 UE4SS。' }
        } else { Write-Host '已有的 UE4SS 保持不变。' }
    }
    if ($Check) { Write-Host "仅检查，待变更文件数 $($changes.Count)"; return }
    if (!$changes.Count) {
        if ($install) { Write-Host '已安装当前版本，无需重复安装。' -ForegroundColor Green }
        else { Write-Host '已经卸载。' -ForegroundColor Green }
        return
    }
    Save-Changes
    if ($install) { Write-Host '安装成功！请从 Steam 启动游戏。' -ForegroundColor Green }
    else { Write-Host '卸载成功。' -ForegroundColor Green }
} catch {
    Write-Host "操作未完成。$($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
