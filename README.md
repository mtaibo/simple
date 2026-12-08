<div align="center">

# Simple

**Minimalist native iOS arcade and puzzle games in one app — no ads, no clutter.**

<br/>

![Version](https://img.shields.io/badge/version-0.2.0-brightgreen)
![Made with](https://img.shields.io/badge/made%20with-Swift-orange)
![Platform](https://img.shields.io/badge/platform-iOS-lightgrey)

</div>

---

Simple is a single native iOS app collecting tactile puzzle and arcade games behind a quiet, Apple-native interface. No banners, no virtual currencies, no fake events.

## Games

- **Shift** — slide geometric blocks into matching edge gates on dense, irregular boards, with axis-locked rails, countdown locks, frozen gates, covered crates, color-only cells, a hard level every five, a one-shot daily puzzle and random Free Play.
- **Drop** — steer a 3D hole across sector-packed arenas with real Bullet rigid-body physics, grow across 8 sizes, dodge dark time-penalty hazards, and swallow every target shape before the countdown runs out.

## Architecture

- **`Sources/SimpleCore/`** — shared game registry, deterministic daily/level seeding (`SplitMix64`), free-play difficulties, local stats and share formatting. Pure Swift.
- **`Sources/ShiftEngine/`** — pure Swift rules for *Shift*, a bitboard solver that measures difficulty, and a generator that packs the board densely and colors each block by peeling a solution, so every level is solvable.
- **`Sources/DropEngine/`** — pure Swift 3D sector-based arena layout, geometric fit metrics (`physicalFitRadius`) and guaranteed-growth level generator for *Drop*.
- **`App/`** — native SwiftUI shell (Home cards + per-game Hub) + 120 Hz SpriteKit (*Shift*) and SceneKit 3D (*Drop*) renderers + procedural `AVAudioEngine` sound and customizable `CoreHaptics`, generated with XcodeGen (`App/project.yml`).

## How to run

Requires Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
make test                                              # run engine unit tests on macOS
cp App/Config/Local.xcconfig.example App/Config/Local.xcconfig
# set DEVELOPMENT_TEAM (and optional DEVICE_UDID) in Local.xcconfig
make open                                              # generate and open the Xcode project
make build-sim                                         # build for iOS Simulator
make device                                            # Release build, install and launch on paired iPhone
```
