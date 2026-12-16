# Embed the comctl32 v6 manifest into the built exe (run after `cargo build`).
#
# Why this is a separate step and not build.rs:
#   A build script runs *before* linking, so the target exe does not exist yet.
#   `embed_resource` compiles the .rc into a .lib which cargo links, but the MSVC
#   linker only promotes RT_MANIFEST from a .res that takes part in the link
#   directly -- through a .lib it silently drops it. RC reports success, the link
#   reports success, and the product simply has no manifest.
#   `mt.exe -outputresource:<exe>;#1` is the documented way to attach one after
#   linking.
#
# Why the manifest is required at all:
#   gpui-fast 0.1.20 imports comctl32!TaskDialogIndirect statically, and only
#   comctl32 v6 exports it. Without the manifest Windows binds v5 (the 1809
#   baseline), and the process dies in the loader with
#   STATUS_ENTRYPOINT_NOT_FOUND (0xC0000139) before any Rust code runs.
#
# Usage:  powershell -NoProfile -ExecutionPolicy Bypass -File scripts\embed-manifest.ps1
#         (add -Exe <path> to target a specific binary)
param(
    [string]$Exe = "",
    [string]$Manifest = "",
    [switch]$CheckOnly
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
if (-not $Exe)    { $Exe = Join-Path $root "target\debug\bot-gpui-pilot.exe" }
if (-not $Manifest) { $Manifest = Join-Path $root "assets\app.manifest" }

if (-not (Test-Path $Exe)) { throw "no such exe: $Exe (run cargo build first)" }
if (-not (Test-Path $Manifest)) { throw "no such manifest: $Manifest" }

# Newest x64 mt.exe under Windows Kits, honouring $env:MT.
function Find-Mt {
    if ($env:MT -and (Test-Path $env:MT)) { return $env:MT }
    $kits = "C:\Program Files (x86)\Windows Kits\10\bin"
    if (Test-Path $kits) {
        $versions = Get-ChildItem $kits -Directory |
            Where-Object { $_.Name -match '^\d' } |
            Sort-Object Name -Descending
        foreach ($v in $versions) {
            $candidate = Join-Path $v.FullName "x64\mt.exe"
            if (Test-Path $candidate) { return $candidate }
        }
    }
    $cmd = Get-Command mt.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    throw "mt.exe not found (install the Windows SDK, or set `$env:MT)"
}

$mt = Find-Mt

if (-not $CheckOnly) {
    & $mt -nologo -manifest $Manifest "-outputresource:$Exe;#1"
    if ($LASTEXITCODE -ne 0) { throw "mt.exe failed with exit code $LASTEXITCODE" }
}

# Verify: read the manifest back out. This is the check that matters -- the whole
# bug was a silent success, so trusting the exit code alone is not enough.
$tmp = [IO.Path]::GetTempFileName()
try {
    & $mt -nologo "-inputresource:$Exe;#1" "-out:$tmp"
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path $tmp) -or (Get-Item $tmp).Length -eq 0) {
        throw "$Exe has no RT_MANIFEST (exit $LASTEXITCODE)"
    }
    $text = [IO.File]::ReadAllText($tmp)
    if ($text -notmatch 'Microsoft\.Windows\.Common-Controls') {
        throw "the manifest in $Exe does not request comctl32 v6"
    }
    Write-Host "[OK  ] comctl32 v6 manifest present in $Exe ($((Get-Item $tmp).Length) bytes)"
} finally {
    Remove-Item $tmp -Force -ErrorAction SilentlyContinue
}
