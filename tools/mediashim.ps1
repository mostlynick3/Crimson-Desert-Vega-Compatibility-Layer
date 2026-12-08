# mediashim.ps1 - build and install the per-user media shim.
#
# The shim is a managed COM class (mediashim\MediaShim.cs) registered in place of
# the game's MPEG4 byte-stream handler for the current user only:
#
#   HKCU\Software\Classes\CLSID\{271C3902-6095-4c45-A22F-20091816EE9E}
#       InprocServer32 = mscoree.dll  (+ Assembly/Class/CodeBase/RuntimeVersion)
#
# Nothing in the game folder is modified. Modes:
#   -Build       compile MediaShim.dll with the .NET Framework csc
#   -Install     build if needed, then register (replaces the MP4 block)
#   -Uninstall   remove the shim and re-apply the plain MP4 block
#   -Restore     remove every per-user override (back to the system handler)
#   -Status      show what is currently registered
#   -Mode <m>    write mediashim.mode ("fail" or "eos")
#
# Usage:
#   powershell -File tools\mediashim.ps1 -Install -Mode fail
#   powershell -File tools\mediashim.ps1 -Status
#   powershell -File tools\mediashim.ps1 -Uninstall

param(
    [switch]$Build,
    [switch]$Install,
    [switch]$Uninstall,
    [switch]$Restore,
    [switch]$Status,
    [string]$Mode = ''
)

$ErrorActionPreference = 'Stop'

$repo   = Split-Path -Parent $PSScriptRoot
$shimDir = Join-Path $repo 'mediashim'
$src    = Join-Path $shimDir 'MediaShim.cs'
$srcEos = Join-Path $shimDir 'EosSource.cs'
$srcHooks = Join-Path $shimDir 'Hooks.cs'
$dll    = Join-Path $shimDir 'MediaShim.dll'
$modeFile = Join-Path $shimDir 'mediashim.mode'
$csc    = 'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe'

$mp4 = @(
    '{271C3902-6095-4c45-A22F-20091816EE9E}', # MPEG4 Byte Stream Handler (the shim target)
    '{59899957-02f6-44ac-a369-7704e65a1364}',
    '{620E38AE-D62C-486B-8339-3DF3C04D88C3}',
    '{A22C4FC7-6E91-4e1d-89E9-53B2667B72BA}',
    '{f81b1b56-7613-4ee4-bc05-1fab5de5c07e}',
    '{11275A82-5E5A-47fd-A01C-3683C12FB196}',
    '{60F9F51E-4613-4b35-AE88-332542B567B8}'
)
$target = $mp4[0]
$bogus  = 'C:\__no_such_dir__\mfmp4srcsnk.dll'

function Do-Build {
    if (-not (Test-Path $csc)) { throw "csc.exe not found at $csc" }
    & $csc /nologo /target:library /out:$dll $src $srcEos $srcHooks
    if ($LASTEXITCODE -ne 0) { throw "csc failed ($LASTEXITCODE)" }
    Write-Host "built $dll"
}

function Apply-Mp4Block {
    foreach ($c in $mp4) {
        $key = "HKCU:\Software\Classes\CLSID\$c\InprocServer32"
        New-Item -Path $key -Force | Out-Null
        Set-ItemProperty -Path $key -Name '(default)' -Value $bogus
        New-ItemProperty -Path $key -Name 'ThreadingModel' -Value 'Both' -PropertyType String -Force | Out-Null
    }
    Write-Host "MP4 block applied (all 7 CLSIDs -> $bogus)"
}

function Do-Install {
    if (-not (Test-Path $dll)) { Do-Build }
    if ($Mode) { Set-Content -Path $modeFile -Value $Mode -Encoding ASCII; Write-Host "mode set to '$Mode'" }
    if (Get-Process CrimsonDesert -ErrorAction SilentlyContinue) { throw 'CrimsonDesert is running - close it first' }
    # Register the probe class under EVERY MP4 CLSID so whichever one the game
    # instantiates shows up in mediashim.log.
    foreach ($c in $mp4) {
        $key = "HKCU:\Software\Classes\CLSID\$c\InprocServer32"
        New-Item -Path $key -Force | Out-Null
        Set-ItemProperty -Path $key -Name '(default)' -Value 'C:\Windows\System32\mscoree.dll'
        Set-ItemProperty -Path $key -Name 'ThreadingModel' -Value 'Both'
        Set-ItemProperty -Path $key -Name 'Class' -Value 'MediaShim.Mp4Handler'
        Set-ItemProperty -Path $key -Name 'Assembly' -Value 'MediaShim, Version=1.0.0.0, Culture=neutral, PublicKeyToken=null'
        Set-ItemProperty -Path $key -Name 'RuntimeVersion' -Value 'v4.0.30319'
        Set-ItemProperty -Path $key -Name 'CodeBase' -Value ('file:///' + ($dll -replace '\\','/'))
        Set-ItemProperty -Path "HKCU:\Software\Classes\CLSID\$c" -Name '(default)' -Value 'MediaShim.Mp4Handler'
    }
    Write-Host "shim registered under all 7 MP4 CLSIDs -> mscoree/MediaShim.Mp4Handler"
}

function Do-Uninstall {
    Remove-Item "HKCU:\Software\Classes\CLSID\$target" -Recurse -Force -ErrorAction SilentlyContinue
    Apply-Mp4Block
}

function Do-Restore {
    foreach ($c in $mp4) { Remove-Item "HKCU:\Software\Classes\CLSID\$c" -Recurse -Force -ErrorAction SilentlyContinue }
    Write-Host 'all per-user MP4 overrides removed'
}

function Do-Status {
    $key = "HKCU:\Software\Classes\CLSID\$target\InprocServer32"
    if (Test-Path $key) {
        $v = Get-ItemProperty $key
        "handler CLSID : $target"
        "InprocServer32: $($v.'(default)')"
        "Class         : $($v.Class)"
        "Assembly      : $($v.Assembly)"
        "CodeBase      : $($v.CodeBase)"
    } else { "handler CLSID $target : not overridden" }
    $blocked = ($mp4 | Where-Object { Test-Path "HKCU:\Software\Classes\CLSID\$_\InprocServer32" }).Count
    "MP4 CLSIDs overridden: $blocked / 7"
    if (Test-Path $modeFile) { "mode          : $(Get-Content $modeFile)" } else { "mode          : <default fail>" }
    if (Test-Path $dll) { "shim dll      : $dll ($((Get-Item $dll).Length) B)" } else { "shim dll      : not built" }
}

if ($Build)    { Do-Build }
if ($Install)  { Do-Install }
if ($Uninstall){ Do-Uninstall }
if ($Restore)  { Do-Restore }
if ($Status -or -not ($Build -or $Install -or $Uninstall -or $Restore)) { Do-Status }
