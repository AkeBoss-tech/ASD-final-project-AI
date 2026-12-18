<h1 align="center">Kenny's Racing Game — AI Remaster</h1>
<p align="center"><b><a href="http://akashdubey.me/ASD-final-project-AI/">▶ Play in your browser</a></b></p>
<p align="center">A full remaster of <a href="https://github.com/AkeBoss-tech/ASD-final-project">Kenny's Racing Game</a> (by Akash Dubey, Bryan Ly & Ani Tiwary), rebuilt in Godot 4.7 for the web.</p>

## What's in it

**25 layouts**: 12 themed circuits plus their reverse layouts, and the **OG Circuit** from the original game.
- Kenny Raceway, Pine Valley, Harbor Nights, Sunset Canyon (river-canyon jump), Crossroads (figure-8 with a bridge), Glacier Pass, Volcano Ridge (lava-canyon jumps), Sky Highway.
- Horizon Cup is available from the start. Win gold to unlock Crop Cop. Try the free Comet RS or save up for the Aero 01 prototype.
- The circuits sit in real terrain, with canyons under the jumps and pillars under the bridges.

**Modes**
- Grand Prix: 5 cups, with points and trophies.
- Quick Race, Time Trial (with your best-lap ghost), Elimination, Checkpoint Rush, Free Practice.
- **2-player split screen** in every one of those modes (toggle PLAYERS on the mode screen), plus a dedicated 2P Versus mode.
- **Pass the Pad**: a 2–4 player party mode. Players take turns setting the fastest lap against the leader's ghost.

**Race rules** (Rules screen, saved between sessions)
- Handling: Arcade / Balanced / Sim.
  - Sim gives real braking distances and tyres that slide at the limit, with no mini-turbos.
- Slipstream: on / off.
- Catch-up: off / AI only / everyone.
- Nitro: on / off.
- Drift turbo: on / off.
- Car contact: on / ghost.
- Presets: Arcade Party, Balanced, Pure Sim, Time Attack.

**22 cars in 4 classes (C/B/A/S)**
- Each car has its own top speed, launch, power band (low-end torque vs. top-end), grip, braking and weight.
- The showroom shows top speed, 0–100 km/h time and cornering G.
- Earn credits by racing, then buy cars and upgrade the engine, turbo, tyres, nitro, brakes and drift charge.

**AI**
- 16 named drivers with ratings and styles: aggressive, defender, consistent, drifter, nitro, rookie.
- They plan corner speeds from each car's real limits, overtake, defend and drift.

**Soundtrack**: every circuit has its own original piece, synthesised from code in `tools/music/`. The OG Circuit keeps the original song.
- Kenny Raceway: chiptune.
- Pine Valley: Celtic jig.
- Harbor Nights: synthwave.
- Sunset Canyon: spaghetti-western surf.
- Crossroads: Eurobeat.
- Glacier Pass: icy ambient.
- Volcano Ridge: metal.
- Sky Highway: liquid drum & bass.
- Menu: lo-fi acid jazz.

Use **Preview music** on the track screen to audition the soundtrack. Reverse layouts share the forward music. Run `python3 tools/music/horizon.py` with NumPy and FFmpeg installed to regenerate the Horizon Cup loops.

| Circuit | Landmarks | Music |
| --- | --- | --- |
| Palm Bay | Palms, lighthouses and tidal flats | Salt Spray · calypso |
| Petal Pass | Cherry trees and pagodas | Silk Road · lo-fi beats |
| Golden Fields | Hot air balloons at sunset | Updraft · disco funk |
| Ion Loop | Neon skyline and a ringed planet | Overvolt · trance |

## Controls
| | Player 1 | Player 2 |
|---|---|---|
| Drive | WASD | Arrow keys |
| Drift | Space | / |
| Nitro | Shift | . |
| Respawn | R | , |
| Camera / look back | C / Q | M / N |

Gamepads are supported (RT throttle, LT brake, RB drift, LB nitro).

**Phones and tablets** (Settings › Steering):
- **Tilt**: turn the phone like a steering wheel. On iPhone, tap once when asked to allow motion access. Without a motion sensor it falls back to the joystick.
- **Joystick**: a floating stick that appears wherever your left thumb lands.
- **Buttons**: big ‹ › pads.

Gas is automatic (hold BRAKE to slow down); switch Auto gas off for a GAS pedal. DRIFT, NITRO and BRAKE sit on the right. Pause, camera, look-back and respawn run along the top. Split-screen is hidden on phones; Pass the Pad still works. Play in landscape; Android goes full screen.

## Building
- Open the project in Godot 4.7.2 and export the **Web** preset. It is single-threaded, so it needs no special server headers.
- Every push to `main` is exported and deployed to GitHub Pages by `.github/workflows/pages.yml`.

To run the automated playtest, where the AI drives your car and the game saves screenshots:
```
godot -- --autotest=volcano_ridge,shots,sim
```

## Code map
- `src/vehicle/`: the raycast-suspension car, the AI and player controllers, and skid marks.
- `src/track/`: spline track data, the mesh/terrain/scenery builder and shaders.
- `src/race/`: race director (modes, laps, rules, catch-up, slipstream), camera, HUD and minimap.
- `src/ui/`: menus, showroom, rules and track select.
- `src/data/`: cars, drivers and tracks.

Assets: Kenney Car Kit and Racing Kit (CC0), plus the original team's models and music.
