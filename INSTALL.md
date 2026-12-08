# Crimson Desert on Radeon Vega 56/64

A Direct3D 12 translation shim that makes **Crimson Desert** run on **AMD Vega**
(GCN5, `gfx900`) under vkd3d-proton, plus a per-user media shim for the game's
title video.

This is for Vega only. Newer cards (RDNA and up) do not need it and it will not
help them.

---

## Requirements

| | |
|---|---|
| **GPU** | AMD Vega 56/64 (GCN5) |
| **Driver** | AMDVLK (`amdvlk64.dll`), stock and unmodified - tested with 31.0.21927.6001 |
| **OS** | Windows 10 or 11, 64-bit |
| **RAM** | 16 GB recommended |
| **Game** | Crimson Desert, PC, GameVersion 1.14.00 |

Tested on one machine only: a single RX Vega 64, Windows 10, 16 GB RAM, AMDVLK
driver 31.0.21927.6001, game build 1.0.0.2079 (GameVersion 1.14.00). Treat it
accordingly.

---

## Install

### 1. Back up first

Open your game's `bin64` folder - the one containing `CrimsonDesert.exe`. If any
file you are about to copy already exists there, **move the original into a
`backup-original\` folder first.** That is your revert path, and it is the only
one you get.

### 2. Copy the files

Copy everything inside `fix\` into your `bin64` folder, so you end up with:

```
...\Crimson Desert\bin64\
    CrimsonDesert.exe             (already there, untouched)
    d3d12.dll                     <- from fix\
    dxgi.dll                      <- from fix\
    dx12bridge.ini                <- from fix\
    Play Crimson Desert.cmd       <- from fix\
    vkd3d\
        d3d12.dll                 <- from fix\vkd3d\
        d3d12core.dll             <- from fix\vkd3d\
```

**Keep the `vkd3d\` subfolder.** `dx12bridge.ini` reads
`RealD3D12=vkd3d\d3d12.dll`. Flatten the folder and the chain breaks.

`fix\dx12bridge.vega.ini` is the same configuration with verbose feature tracing
and shader dumping left on - use it only when collecting diagnostics.

### 3. Empty the AMD shader cache

Delete the **contents** of:

```
%LOCALAPPDATA%\AMD\DxcCache
```

Keep the folder, delete what is inside it. An oversized shader cache has made
the game sit on "Compiling Shaders" forever before; this is the cheapest fix for
that failure and costs only recompilation time.

> **Never delete `%LOCALAPPDATA%\AMD\DxCache`** - no second `c`. Different
> folder, held open by the Radeon service.

### 4. Register the media shim

The game presents its title video through a D3D12 -> D3D11 shared texture, which
vkd3d cannot import on real Windows. Without help the game either crashes in
that path or never finishes the title sequence. `mediashim/` replaces the
MPEG-4 byte-stream handler for your user only.

`real` mode runs the genuine MP4 pipeline: the shim intercepts the
shared-resource open, hands Media Foundation an ordinary D3D11 texture, and
copies the decoded frames into the game's D3D12 texture. The title video is
shown. `wav` mode is the fallback if that misbehaves: it feeds Media Foundation
a short silent WAV source instead, so the title sequence finishes without video.

```powershell
powershell -ExecutionPolicy Bypass -File tools\mediashim.ps1 -Install -Mode real
# fallback: no video, title sequence still completes
powershell -ExecutionPolicy Bypass -File tools\mediashim.ps1 -Install -Mode wav
```

This builds `mediashim\MediaShim.dll` with the .NET Framework compiler if it is
missing, and registers it for the seven MP4 CLSIDs under
`HKCU\Software\Classes\CLSID`. Nothing in the game folder is changed.

Keep the repository where it is: the registration points at
`<repo>\mediashim\MediaShim.dll`. If you move it, re-run this step.

### 5. Launch

Run **`Play Crimson Desert.cmd`** from the `bin64` folder, or start the game
normally.

The launcher measures the AMD cache folders, empties them only if they are over
budget, prints free RAM and commit headroom, and then starts the game. It is a
plain text file - read it before you run it.

### 6. The first launch is slow

Every shader compiles from scratch. Later launches are much faster. Twenty
minutes on the compile screen is not necessarily a hang; forty is.

Optional: AMDVLK stores compiled pipelines in an archive under
`%LOCALAPPDATA%\AMD\VkCache`, but names it per launch unless told otherwise. A
fixed name measured 376 s -> 261 s to the title media stage on RX Vega 64:

```powershell
$cache = "$env:LOCALAPPDATA\CrimsonVegaCache"
New-Item -ItemType Directory -Force $cache | Out-Null
[Environment]::SetEnvironmentVariable('AMD_VK_PIPELINE_CACHE_FILENAME','CrimsonVega','User')
[Environment]::SetEnvironmentVariable('AMD_VK_PIPELINE_CACHE_PATH',$cache,'User')
[Environment]::SetEnvironmentVariable('AMD_SHADER_DISK_CACHE_PATH',$cache,'User')
```

Set each value to `$null` to remove them.

---

## Uninstall

Delete the files you copied and restore anything from `backup-original\`. Then
undo the per-user changes:

```powershell
powershell -ExecutionPolicy Bypass -File tools\mediashim.ps1 -Restore
```

and remove the optional `AMD_*` environment variables (see step 6) if you set
them. No game file was modified.

---

## Verify the download

```
dd77e3cb61fd3a4a834d5a76af32e26e  fix\d3d12.dll                        3,615,618
451a89e5f0420b96fdad6633d7d79daa  fix\dxgi.dll                           191,287
c06626bca1f5337281a88352be127c2a  fix\dx12bridge.ini                       9,169
7107921f325841d92d58de3e4e78e9dc  fix\Play Crimson Desert.cmd           11,611
d72e6f233b1b9ccc8bb6ea4d609b822a  fix\vkd3d\d3d12.dll                    267,221
cc9609de05731169daff6ae51bb2cd31  fix\vkd3d\d3d12core.dll              8,865,473
e199a2cc94d332f73e7763925bd6b3ff  source\vkd3d-proton-3.0.1.patch
```

The SHA-256 versions are in [`SHA256SUMS.txt`](SHA256SUMS.txt).

---

## What doesn't work

### 1. The title video runs through a CPU bridge

The video's D3D12 -> D3D11 shared texture cannot be imported under vkd3d on
Windows, so the media shim copies each decoded frame D3D11 -> CPU -> D3D12. The
video plays, but at a reduced frame rate and one frame behind the decoder, and
the copy costs render-thread time while it is on screen. The copy interval can
be tuned with the `MEDIASHIM_COPY_MS` environment variable (default 100 ms).
`-Mode wav` skips the video entirely if you prefer the old behavior.

### 2. Depth-only pixel-shader stripping can't be turned off

`StripPSFromDepthOnly` in the ini is load-bearing. Setting it to `0` produces
pipeline refusals and the game dies. Leave it alone.

### 3. Stutters when new content streams in

New pipeline variants are compiled the first time they appear, and the render
thread waits for them. The on-disk pipeline archive makes each of them a
one-time cost, but the first encounter still pauses.

---

## If it goes wrong

**Stuck on "Compiling Shaders" forever.** Empty `%LOCALAPPDATA%\AMD\DxcCache`
again, close everything else, and check the commit-available number the launcher
prints.

**Game exits immediately, or reverts to an error about D3D12.** Confirm the
`vkd3d\` subfolder survived the copy with both DLLs inside it, and that
`dx12bridge.ini` sits next to `d3d12.dll` rather than inside `vkd3d\`.

**It worked, then stopped after you changed a setting in the ini.** Restore
`dx12bridge.ini` from this package. Several levers in it are load-bearing and
their failure mode is death at the compile screen, not a warning.

**Black or corrupted geometry that used to be fine.** Move
`%LOCALAPPDATA%\AMD\DxcCache` and any vkd3d pipeline cache aside. A stale cache
can serve pipelines built for an older interface and fails silently.

**Nothing above helped.** Delete the files you copied, restore your backup, and
you are exactly where you started.

---

## What's in this package

```
README.md                           project overview
fix\                                the files that go in bin64
fix\Play Crimson Desert.cmd          cache guard + launcher
fix\cache-guard-notes.md            why the launcher deletes what it deletes
fix\licenses\                       LGPL-2.1 and MIT texts for upstream projects
mediashim\                          managed COM media shim (MP4 handler)
source\...vkd3d-proton-3.0.1.patch      modified vkd3d-proton source (LGPL obligation)
tools\                              install, launch and diagnostic scripts
docs\vega-faults.csv                shader fault hashes from archived runs
```

---

## Licences and credit

**vkd3d-proton** - LGPL-2.1-or-later. The `d3d12core.dll` here is a **modified**
build, so sections 4 and 6 require the corresponding modified source to ship with
it. It does: `source\vkd3d-proton-3.0.1.patch`, against upstream
v3.0.1.

```bash
patch -p1 < vkd3d-proton-3.0.1.patch
```

**dxil-spirv** - MIT, "Copyright (c) 2019-2022 Hans-Kristian Arntzen for Valve
Corporation". Vendored bc-decoder (Baldur Karlsson) and glslang (The Khronos
Group) are MIT and their notices ship inside it.

**AMD's Vulkan driver is stock and unmodified.**

**No Crimson Desert file is modified or redistributed.** Pearl Abyss made the
game; this package contains none of it.

Credit where it belongs:

- **Józef Kucia** (1985-2020), who wrote vkd3d and led it until his death.
  Nothing here exists without his work.
- **Hans-Kristian Arntzen**, for vkd3d-proton and dxil-spirv.
- **Philip Rebohle** and **Joshua Ashton**, core vkd3d-proton maintainers.
- **All vkd3d-proton contributors** - the unedited `AUTHORS` file ships in
  `fix\licenses\`.
- **Valve Corporation**, which funds the work that makes D3D12 games run on
  Vulkan.

---

## Honest disclaimer

This is unofficial, unaffiliated with AMD, Valve or Pearl Abyss, and warranted
for nothing. It was tested on exactly one Vega 64 in one machine. It might not
work on yours.

Keep your backup.
