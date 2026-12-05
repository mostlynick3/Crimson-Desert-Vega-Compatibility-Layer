# Roadmap: making Vega 56/64 playable

Status: **not playable**. The startup capability gate is solved; shader compilation is not.
This file is the hand-off plan. Work items are ordered by dependency.

## Known facts (do not re-derive)

- Vega natively reports FL 12_1 and FP16. Only SM 6.6 needs forging; the shim does this.
- `RealD3D12=system` returns the "required feature" error even with OPTIONS12 forged —
  the vkd3d-proton chain is mandatory.
- With vkd3d-proton, the first launch compiles for ~8 minutes and writes a 42 MB
  `vkd3d-proton.cache.write`, but the window stays black and `Responding=False`.
- The repo's GPU allowlist is not the blocker (it produces a different dialog).
- No-op shader stubs stop the XeSS crash but starve the engine of ExecuteIndirect
  draw arguments, so it hangs. Stubs are a diagnostic, not a fix.
- The observed long run reported: 3392 modules rewritten, 1293 flagged,
  **39 still in the fault band**, all high-fanout `IsHelperInvocation`
  (fanout 577-813), e.g. `6884a60abf9e3bb6`, `d328601aa0019098`,
  `79ab9d7cf13a47cb`, `b03ff449413083da`, `e89aa73dd232cccc`, `786d6cb3e633d339`.

## Prerequisites

- [x] Locate the **shim source** — attempted 2026-12-05: not available. Both upstream
      repos have only a `main` branch; `source/` contains only the vkd3d-proton patch;
      no published source matches the `spirvtriage` / `dx12bridge` strings. Do not plan
      around rebuilding the shim binary.
- [x] **Alternate path (no shim source needed):** done. `tools/collapse_ishelper.ps1`
      collapsed 28 real modules and drove the fault band 39 -> 0;
      `tools/make_ps_stub.ps1` stubbed 3 refusing pixel shaders and cleared all
      pipeline failures. The in-game cursor loaded.
- [ ] **Remaining work changed character.**Rounds 7-8 reach draw submission with 0
      faults and 0 pipeline failures, then hang (`AppHangTransient` in WER). Shader
      work is complete; the remaining problem is a render-loop / ExecuteIndirect
      hang. Next diagnostic: capture the hang with RenderDoc or gfxreplay and inspect
      the emulated command stream, or patch `vkd3d-proton`'s DGC unroll path. Further
      shader stubbing is not useful.
- [ ] Install a C++ toolchain: VS2022 Build Tools (Desktop C++), Windows SDK, CMake, Ninja.
      None are present on the test machine.
- [ ] Record the exact game build (`1.0.0.2079`) and driver (`31.0.21927.6001`) in every test.

## Work items

1. **Preserve the evidence.** `dx12bridge.d3d12.log` is overwritten on every launch.
   After a run, copy it to `captures/<date>-<gameversion>-<driver>/` before relaunching.
   Then run `tools/collect_faults.ps1 -Log <archived log>` to produce the CSV of every
   hash still in the fault band. The current `docs/vega-faults.csv` is empty because
   the long run's log was overwritten.

2. **Isolate one failing module.** Pick the lowest-fanout hash from the CSV. Its SPIR-V
   is in `bin64\shader-dump\<hash>.spv` (note: dumped instruction headers have the
   16-bit halves swapped). Disassemble with a *current* SPIRV-Tools build (the one
   shipped with the game cannot decode SPIR-V 1.3) and identify the construct that
   makes GCN5's compiler spin.

3. **Extend the rewrite rule.** The Polaris rule collapses a limited number of
   `IsHelperInvocation` loads/queries. Vega's failing modules have fanout 577-813 and
   the existing route leaves them in the fault band. Add a route that handles that
   range without changing shader observable behaviour. This lives in the shim binary,
   not in the shipped vkd3d patch — hence the prerequisite.

4. **Rebuild.** Apply `source/vkd3d-proton-3.0.1-rx580-polaris.patch` to vkd3d-proton
   3.0.1, add any GCN5-specific dxil-spirv transforms from Task 3, and rebuild
   `d3d12.dll` + `vkd3d/d3d12core.dll`.

5. **Test matrix.** Vega 56 (56 CUs) and Vega 64 (64 CUs); at least one newer
   Adrenalin build; game 1.0.0.2079 and, if obtainable, 1.14.00. For each: full
   first compile, then a cached launch. Archive every log.

6. **Package.** Add `fix/dx12bridge.vega.ini`, publish SHA256SUMS, and update
   `docs/VEGA.md` from "not playable" to the measured result. Remove the experimental
   stub tool from the install path once a real fix exists.

## Acceptance criteria

- No "Device does not support the required feature" dialog.
- First launch completes compilation without a permanently black window.
- Cached launch reaches a rendered scene (title screen or gameplay) on Vega 56 and 64.
- `bin64` still contains only loose files; no game files modified.

## Out of scope

- Making the game officially supported by Pearl Abyss.
- Any change to DRM/anti-tamper or game executables.
- Forcing feature bits the GPU cannot honour without a software emulation path.
