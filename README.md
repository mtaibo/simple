<picture>
  <source media="(prefers-color-scheme: dark)" srcset="./assets/hero-dark.svg" />
  <source media="(prefers-color-scheme: light)" srcset="./assets/hero-light.svg" />
  <img alt="Simple — Minimalist native iOS arcade and puzzle games — no ads, no clutter." src="./assets/hero-light.svg" width="640" />
</picture>

A single native iOS app collecting tactile 120 Hz puzzle and arcade games behind a quiet Apple-native interface. No ad banners, no virtual currencies and no fake live events. In active development.

## Games

| Game | How it plays | Renderer |
|---|---|---|
| **Shift** | Slide geometric blocks into matching edge gates on dense, irregular boards with axis-locked rails, countdown locks, frozen gates, covered crates, color-only cells, campaign time stars, a one-shot daily puzzle and Free Play. | `SpriteKit · 120 Hz` |
| **Drop** | Steer a 3D hole across shaped, sector-packed arenas with real rigid-body physics, grow across 8 sizes, dodge dark time-penalty hazards and swallow every target shape before the countdown expires. | `SceneKit · Bullet · 120 Hz` |

## What's inside

| Module | What it does | Stack |
|---|---|---|
| **[`Sources/SimpleCore/`](Sources/SimpleCore/)** | Shared game registry, deterministic daily/level seeding (`SplitMix64`), free-play difficulties, local stats and share formatting. | `Pure Swift` |
| **[`Sources/ShiftEngine/`](Sources/ShiftEngine/)** | Rules for *Shift*, a bitboard solver that measures difficulty, and a constructive generator that packs boards densely and peels a valid solution so every level is guaranteed solvable. | `Pure Swift` |
| **[`Sources/DropEngine/`](Sources/DropEngine/)** | 3D sector-based arena layout, geometric fit metrics (`physicalFitRadius`) and guaranteed-growth level generator for *Drop*. | `Pure Swift` |
| **[`App/`](App/)** | Native SwiftUI shell (Home cards + per-game Hub), 120 Hz SpriteKit/SceneKit renderers, procedural `AVAudioEngine` audio and customizable `CoreHaptics`. | `SwiftUI · SpriteKit · SceneKit` |

## Tech stack

| Layer | Technology |
|---|---|
| **Engines** | Pure Swift Packages (`SimpleCore`, `ShiftEngine`, `DropEngine`) · Swift Testing |
| **UI & Rendering** | SwiftUI · SpriteKit (2D) · SceneKit (3D) at 120 fps |
| **Feedback** | Procedural `AVAudioEngine` · `CoreHaptics` |
| **Project** | XcodeGen (`App/project.yml`) |

## How to run

Requires Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
git clone https://github.com/mtaibo/simple && cd simple
make test                                              # run engine unit tests on macOS
cp App/Config/Local.xcconfig.example App/Config/Local.xcconfig
# set DEVELOPMENT_TEAM (and optional DEVICE_UDID) in Local.xcconfig
make open                                              # generate and open Simple.xcodeproj
make build-sim                                         # build for iOS Simulator
make device                                            # Release build, install and launch on paired iPhone
```

---

<sub>Part of <a href="https://www.migueltaibo.com">migueltaibo.com</a> &nbsp;·&nbsp; <a href="https://github.com/mtaibo">GitHub</a></sub>
