# Vega 56 / 64 (GCN5) status — experimental, NOT playable

This branch records work to extend the Polaris shim to RX Vega 56/64 (`0x687F`, GCN5,
wave64). **The original startup error is fixed, but the game still does not reach
gameplay.** Read this before using anything here.

The ordered hand-off plan is [ROADMAP.md](../ROADMAP.md). Note that
`dx12bridge.d3d12.log` is overwritten on every launch — archive it before relaunching
or the fault-hash evidence is lost.

## Latest result (rounds 1-8)

- `tools/collapse_ishelper.ps1` collapsed repeated `OpIsHelperInvocationEXT` reads
  in 28 real shader modules (813 -> 1 per shader). Fault band went **39 -> 18 -> 6 -> 0**.
- `tools/make_ps_stub.ps1` stubbed three pixel shaders whose pipelines Vega refused
  (`7200a1374b563eec`, `81a73d6ac41ead4d`, `fe7361223c65057b`). Pipeline failures went
  to zero; the in-game cursor was observed to load.
- Round 8 reached: 0 shader faults, 0 pipeline failures, `ExecuteIndirect` and
  `RSSetShadingRate` commands being issued — then the process hung and exited.
  Windows Error Reporting logged `AppHangTransient` for `CrimsonDesert.exe 1.0.0.2079`.
- No shader compile spin, no device-lost error, no crash dump. The remaining failure
  is a runtime/render-loop hang, likely in the emulated GPU-driven command path
  (`ExecuteIndirect` unrolling / DGC emulation), not in shader compilation.

**Still not playable.** The next diagnostic needs a real GPU/debugger capture
(RenderDoc/gfxreplay) of the hang, or source-level changes to vkd3d-proton's
`ExecuteIndirect` emulation. More stub iterations will not help at this stage.

## Definitive debugger result

Using the official Microsoft `cdb.exe` (extracted from the hash-verified WinDbg
MSIX bundle) attached to the frozen process with `~* kc`, the hot thread's call
site chain is:

```
win32u!NtUserReleaseDC
gdiplus!GdipDisposeImage
gdiplus!GdipGetImageRawFormat
gdiplus!GdipCreateBitmapFromScan0  (repeated)
gdiplus!GdipDrawImageRectRect
gdiplus!GdipDrawImageRectRectI
CrimsonDesert!... -> USER32!DispatchMessageW
```

The game is spinning in **GDI+ image drawing inside its own message loop**, not
in D3D12, vkd3d-proton, or the AMD driver. GPU utilisation from the game is ~0
and the shim log is frozen before any feature query. This is application-side
behaviour (a software-drawn loading/UI screen), which a D3D12 interception layer
cannot change. The graphics-side work is complete: 0 shader faults, 0 pipeline
failures; the remaining blocker is inside the game executable itself.

## What was measured on RX Vega 64 (driver 31.0.21927.6001)

| Capability | Vega 64 | Game requirement | Result |
|---|---|---|---|
| D3D12 feature level | 12_1 (`dxdiag`) | 12_1 | OK natively |
| Native FP16 (`D3D12_OPTIONS4.Native16BitShaderOpsSupported`) | 1 | 1 | OK natively |
| Shader Model 6.6 | driver returns 6.5 | 6.6 | **forged by shim** |
| Wave lanes (`D3D12_OPTIONS1`) | min 64, max 64 | 32 (`[WaveSize(32)]`) | gap |
| Vulkan subgroup | min/max 64, `shaderFloat16=true` | min <= 32 <= max | gap |
| `D3D12_OPTIONS12` enhanced barriers (native-driver path) | 0 | game gate | forging it returned the error anyway |

The hex in `Device does not support the required feature. : 0x...` is a packed
capability fingerprint and differs per GPU/driver (reports exist for 580, 6600 XT,
Vega 64). It is not a single feature ID; dump the real caps instead.

## What works

- The full Vidith007 shim installs and loads on Vega. Its log confirms:
  `FeatureLevel=0xC100`, `SM=0x66`, `VRS tier 2`, subgroup spoof, AGS neutralised.
- The "required feature" dialog no longer appears. `SHADER_MODEL` queries are
  answered 6.6 even though the driver reports 6.5.
- `RealD3D12=system` (native AMD driver) was tested: the feature error returns even
  with `EnhancedBarriersSupported` and `RelaxedFormatCastingSupported` forged, so
  the vkd3d-proton chain is required.

## What is still broken

- Through vkd3d-proton, Vega's GCN5 compiler spins on a set of large fragment/compute
  modules (34k-43k words). The shim's watchdog reports `compiler spin, not slow
  progress`. The process stays alive with a black window, ~2-3.5 GB system RAM and
  ~1-2 GB VRAM, but is `Responding=False`.
- Minimal hand-written SPIR-V stubs that write nothing crash `libxess.dll` (XeSS
  expects colour outputs). `tools/build_vega_stubs_native.ps1` generates stubs that
  keep each module's exact interface and zero all Output variables; those stop the
  crash but leave the game waiting forever, because the substituted compute shaders
  generate the draw arguments the engine needs.

## Tools in this branch

- `tools/build_vega_stubs_native.ps1` — dependency-free SPIR-V rewriter. Reads
  `bin64\shader-dump\<hash>.spv`, replaces only the entry function body, writes
  `bin64\shader-substitute\<hash>.spv`.
- Note: the shim's dumped `.spv` files have 16-bit-swapped instruction headers
  (`opcode` in the low half, `wordCount` in the high half). The tool normalises them
  and emits standard SPIR-V.
- `tools/build_vega_stubs.ps1` — earlier SPIRV-Tools-based attempt. Kept for
  reference only: the `spirv-tools-shared.dll` shipped with the game is too old to
  decode SPIR-V 1.3 modules.

## Reproduction

1. Install the stock `fix/` files into `bin64` (see `INSTALL.md`).
2. In `dx12bridge.ini` set `DumpShaderModules=1` and `TraceFeatureQueries=1`.
3. Launch once, wait ~100 s, then stop the process. Real modules appear in
   `bin64\shader-dump`.
4. Run `tools/build_vega_stubs_native.ps1` with the hashes reported by the shim.
5. Launch again. Expect a black window and a hung process, not gameplay.

## Next work needed

- A GCN5-specific vkd3d-proton patch (or shader rewrite) that preserves the
  *behaviour* of the compute shaders while avoiding the compiler spin — stubbing
  them to no-ops is not enough.
- Alternatively, confirm whether Vega's Windows D3D12 driver can execute SM 6.6
  `[WaveSize(32)]` DXIL at all; if not, software emulation is unavoidable.

No game files were modified; everything lives in loose DLLs/INI files in `bin64`.
Backup of the pre-existing files is in `bin64\backup-before-vidith\`.

## Binary patch attempt (negative result)

Static PE analysis found two `MessageBoxA` call sites in `CrimsonDesert.exe`
(file offsets `0xDDB58A7`, `0x166A1839`). Both were patched to `mov eax,1; nop`
with a verified backup (`backups/CrimsonDesert.exe.original`, git-ignored).
Result: no change in behaviour � the game still reaches 0 shader faults,
0 pipeline failures, `ExecuteIndirect` draws, then exits. No driver reset or
Windows error event was logged. The installed executable was restored to its
original hash `d390082d682c79c56aed6da138ca96ddeaf5b8c6fdf6971e0cfccca45de1a38e`.
Dialogs are not the final blocker; do not re-apply this patch expecting a fix.

## Final debugger finding (2026-12-06)

- Game exit is preceded by a second-chance C++ exception (`e06d7363`) thrown from
  `d3d11.dll` (`_s_ThrowInfo` at `d3d11.dll+0x22D740`).
- Exception object is a raw `long`; value = `0x80004005` (E_FAIL).
- Call stack at exit: `KERNELBASE!RaiseException` -> `msvcrt!_unDNameEx` ->
  `d3d11!D3D11CoreCreateDevice+0x8085` -> game frames.
- `D3D11CreateDevice` and `D3D11CreateDeviceAndSwapChain` both returned S_OK when
  explicitly broken on, so the E_FAIL comes from a later D3D11 operation.
- `MFPlat.dll` and `msmpeg2vdec.dll` are loaded, consistent with a D3D11 video
  decode path failing on this Vega / virtual-display setup.
- No driver reset or Windows error event is logged; the game simply terminates on
  the unhandled exception.
- This is application/media-side and cannot be corrected from the D3D12 shim.
