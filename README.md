# Crimson Desert on Radeon Vega 56/64 (GCN5)

**Crimson Desert refuses to start on Vega under vkd3d.** This makes it run.

The game asks for Direct3D 12 feature level 12_1, native 16-bit float shaders and
Shader Model 6.6. Vega reports most of that natively, but not all of it - so this
project answers the capability checks through a D3D12 shim, then repairs every
place where that answer turns out to be a lie.

Status: **experimental, playable.** The title UI comes up, audio and input work,
the title video plays, and the game reaches gameplay. Expect long first loads and
driver-level rough edges - see [what doesn't work](INSTALL.md#what-doesnt-work).

---

## Requirements

| | |
|---|---|
| **GPU** | AMD Vega 56/64 (GCN5, `gfx900`) |
| **Driver** | AMDVLK (`amdvlk64.dll`), stock and unmodified - tested with 31.0.21927.6001 |
| **OS** | Windows 10 or 11, 64-bit |
| **RAM** | 16 GB recommended |
| **Game** | Crimson Desert, PC, GameVersion 1.14.00 |

Tested on one machine only: a single RX Vega 64, Windows 10, 16 GB RAM, AMDVLK
driver 31.0.21927.6001, game build 1.0.0.2079 (GameVersion 1.14.00).

---

## Quick start

1. Copy the contents of `fix\` into the game's `bin64` folder (back up first).
2. Register the media shim for your user:
   `powershell -ExecutionPolicy Bypass -File tools\mediashim.ps1 -Install -Mode real`
   (`-Mode wav` is the fallback if you would rather skip the title video.)
3. Launch the game.

Full details, uninstall and troubleshooting: **[INSTALL.md](INSTALL.md)**.

---

## What's in this repo

```
fix/                      files that go in bin64, plus the launcher and licences
source/                   the modified vkd3d-proton source, as a patch
mediashim/                managed COM replacement for the MP4 byte-stream handler
tools/                    install, launch and diagnostic scripts
docs/vega-faults.csv       shader fault hashes from the archived runs
```

The stack:

```
CrimsonDesert.exe
  -> bin64\d3d12.dll                     the D3D12 shim (capability answers, fixups)
     -> bin64\vkd3d\d3d12.dll + d3d12core.dll   vkd3d-proton (D3D12 -> Vulkan)
        -> AMDVLK -> Vega 56/64
```

On top of that, `mediashim/` replaces the MPEG-4 byte-stream handler for the
current user only (HKCU, fully reversible). The game's title video is presented
through a D3D12 -> D3D11 shared texture, which vkd3d cannot import on real
Windows. In `real` mode the shim runs the genuine MP4 pipeline, returns an
ordinary D3D11 texture where the unimportable one would be, and copies the
decoded frames into the game's D3D12 texture, so the title video is shown.
`wav` mode is the fallback: it hands Media Foundation a short silent WAV source
instead, so the title sequence finishes quickly without video.

Compiled pipelines are kept in AMDVLK's on-disk archive, so the slow first
launch pays for the shaders once. Details are in INSTALL.md.

---

## What doesn't work

- The title video is bridged through the CPU, so it runs at a reduced frame rate
  and one frame behind the decoder.
- The first launch is slow - every shader compiles from scratch.
- Stutters when new content streams in and its pipeline variants compile for
  the first time.

---

## Origin

This fork exists because of the **RX 580 fix by Vidith007**
([RX-580-CRIMSON-DESERT-FIX](https://github.com/Vidith007/RX-580-CRIMSON-DESERT-FIX)) -
the origin and inspiration of this project. The D3D12 shim and the vkd3d-proton
changes come from there; this branch ports and extends them for Vega.

## Credit

Almost none of the hard parts of this stack were written here. It is a small
correction applied to an enormous amount of other people's work.

- **[Józef Kucia](https://www.winehq.org/news/2020082401)** (1985-2020), who wrote
  vkd3d and led it until his death. Nothing here exists without his work.
- **Hans-Kristian Arntzen**, for [vkd3d-proton](https://github.com/HansKristian-Work/vkd3d-proton)
  and [dxil-spirv](https://github.com/HansKristian-Work/dxil-spirv).
- **Philip Rebohle** and **Joshua Ashton**, core vkd3d-proton maintainers.
- **All vkd3d-proton contributors** - the unedited `AUTHORS` file ships in
  [`fix/licenses/`](fix/licenses/).
- **Valve Corporation**, which funds the work that makes D3D12 games run on
  Vulkan at all.
- **Pearl Abyss** made Crimson Desert. No file of theirs is modified or
  redistributed here.

## Licence

Apache-2.0 for this project's own work; the bundled vkd3d-proton binaries and
sources are LGPL-2.1-or-later. See [LICENSE](LICENSE) and [NOTICE](NOTICE).
