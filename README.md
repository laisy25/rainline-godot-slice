# RAINLINE · Godot 4.8 top-down racer (feasibility slice)

A playable, original top-down arcade racer built to validate the delivery path
for a larger Godot racing task package. This repository is the **vertical
slice / reference candidate**, not yet the full task package: the authored
original brief, starter stubs, expanded acceptance suite, audio and playtest
rubric are still to be assembled around this core.

![Race screenshot](evidence/race.png)

## What works now

- Closed 1,622 m harbour circuit with 18 m asphalt, shoulders, puddles,
  barriers, start line and six ordered checkpoints.
- Six cars, three laps, 3.25 s countdown, a deterministic 60 Hz simulation and
  five AI drivers that use the same vehicle model as the player.
- Arcade handling: throttle, brake/reverse, speed-sensitive steering, wet grip,
  puddles, wall and car contact, handbrake drift that charges a boost meter.
- Race rules: ordered checkpoints, start-line crossing alone never awards a
  lap, lap splits, finish classification, pause and restart.
- 1280×720 presentation: procedural Harbour Loop city, rain, lights, skid
  marks, minimap, HUD, menu and results screen. No textures, models, fonts or
  audio files are downloaded at runtime.
- A headless regression runner and scripted screenshot/result capture modes.

## Run

Requires **Godot 4.8 stable** (verified with `4.8.stable.official.6b1d9928d`,
Windows 11 x64, NVIDIA GLES3 Compatibility renderer). No plugins or addons.

```powershell
# Open in the editor, or run from the command line
godot --path . --resolution 1280x720
```

Keyboard controls:

| Action | Input |
| --- | --- |
| Throttle | W / Up |
| Brake / reverse | S / Down |
| Steer | A D / Left Right |
| Drift (charges boost) | Space |
| Boost | Shift |
| Restart | R |
| Pause | Esc |
| Start / retry from results | Enter |

A gamepad can steer with the left stick, throttle with A, brake with B, drift
with X and boost with Y.

## Verify

```powershell
# Point -Godot at any Godot 4.8 console/editor executable
./tests/run_tests.ps1 -Godot "C:\path\to\Godot_v4.8-stable_win64_console.exe"
```

```bash
# Linux/macOS
GODOT_BIN=/path/to/godot ./tests/run_tests.sh
```

The runner exits non-zero on a failed check, a GDScript parse/runtime error, or
a missing zero-failure summary. The current suite has **35 checks** covering
track geometry, countdown lock, throttle/brake/steer, boost consumption,
start-line anti-cheat, ordered gates, a full three-lap AI race, three lap
splits, rival progress and wall containment. The full race is simulated at
60 Hz, not real time; the verified reference run finishes at **293.88 s**, with
five rivals all making real progress.

Screenshot modes (windowed rendering, not headless):

```powershell
godot --path . --resolution 1280x720 -- --capture=evidence/race.png --capture-at=5.5
godot --path . --resolution 1280x720 -- --capture=evidence/menu.png --menu
godot --path . --resolution 1280x720 -- --capture=evidence/results.png --finish --capture-at=0
```

`--finish` fast-forwards the deterministic race to classification before
capture; it is a development mode, not gameplay.

## Architecture

| File | Responsibility |
| --- | --- |
| `src/track_data.gd` | Closed Catmull-Rom centreline, 2 m sampling, gates, puddles, nearest-point projection and lateral distance. |
| `src/vehicle.gd` | Arcade vehicle state and a fixed-step handling model shared by player and AI. |
| `src/ai_driver.gd` | Deterministic racing-line driver with curvature lookahead and lane offsets. |
| `src/race_sim.gd` | Race phases, countdown, checkpoint/lap order, standings, track limits and contacts. |
| `src/main.gd` | Presentation, input, camera, 60 Hz accumulation, procedural city/track/car drawing and capture modes. |
| `src/hud.gd` | Menu, race HUD, minimap, warnings, pause and results overlays. |
| `src/rain.gd` | Screen-space rain sheet. |
| `tests/test_runner.gd` | Headless deterministic checks and full-race soak. |

Rules and vehicle state are independent of the view, so acceptance checks do
not need screenshots or OCR. The only public API a solver would need to honour
is the small set of methods used by `test_runner.gd`.

## Known limits of this slice

- No audio yet; engine/boost/contact/UI sounds are planned for the complete
  reference package.
- One circuit and one arcade car class; no setup/tuning garage, career or
  multiplayer.
- The public test suite targets the simulation layer. A real `Input`-injection
  smoke test through `main.tscn`, pause/restart assertions, out-of-order gate
  assertions and deterministic replay checks are planned for the task package.
- Linux/macOS rendering has not been exercised in this environment.

## Provenance and licence

All game code, circuit geometry, procedural art, UI and screenshots in this
repository were created for this slice. No third-party art, audio, fonts,
models or datasets are included. The Godot engine and its bundled fallback
font are external tools distributed under their own licences and are not
vendored here.

- Game code: MIT (see `LICENSE`).
- Art, documentation and evidence screenshots: CC0 1.0 (see
  `ASSET_LICENSES.md`).
- These licences permit training, evaluation, modification, redistribution and
  commercial use. Attribution is appreciated but not required for the CC0
  portions.
