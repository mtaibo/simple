<picture>
  <source media="(prefers-color-scheme: dark)" srcset="./assets/hero-dark.svg" />
  <source media="(prefers-color-scheme: light)" srcset="./assets/hero-light.svg" />
  <img alt="Simple: Minimalist native iOS arcade and puzzle games, no ads or clutter." src="./assets/hero-light.svg" width="840" />
</picture>

<p>
  <a href="https://www.migueltaibo.com"><strong>migueltaibo.com</strong></a> &nbsp;·&nbsp;
  <a href="https://github.com/mtaibo">GitHub</a>
</p>

A single native iOS app collecting tactile 120 Hz puzzle and arcade games behind a quiet Apple-native interface. No ad banners, no virtual currencies and no fake events. Currently in active development.

<p>
  <sub>
    <strong>Contents</strong> &nbsp;·&nbsp;
    <a href="#why-i-built-it">Why I built it</a> &nbsp;·&nbsp;
    <a href="#what-it-does">What it does</a> &nbsp;·&nbsp;
    <a href="#architecture">Architecture</a> &nbsp;·&nbsp;
    <a href="#how-it-was-built">How it was built</a> &nbsp;·&nbsp;
    <a href="#how-to-run">How to run</a>
  </sub>
</p>

## Why I built it

Mobile puzzle and arcade games are buried under ads, coins and noisy popups. I wanted a calm native collection where only the game mechanics matter.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="./assets/why-dark.svg" />
  <source media="(prefers-color-scheme: light)" srcset="./assets/why-light.svg" />
  <img alt="Why Simple was built: zero dark patterns, 120 Hz tactile feel, guaranteed solvable, one quiet shell." src="./assets/why-light.svg" width="840" />
</picture>

## What it does

Two playable 120 Hz native games live in the shell today, each backed by deterministic daily seeds and pure Swift level generators.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="./assets/pillars-dark.svg" />
  <source media="(prefers-color-scheme: light)" srcset="./assets/pillars-light.svg" />
  <img alt="Simple games: Shift in SpriteKit and Drop in SceneKit with Bullet physics." src="./assets/pillars-light.svg" width="840" />
</picture>

## Architecture

Game rules, solvers and procedural generators live in pure Swift packages tested on macOS, completely decoupled from the SwiftUI shell and SpriteKit/SceneKit renderers.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="./assets/architecture-dark.svg" />
  <source media="(prefers-color-scheme: light)" srcset="./assets/architecture-light.svg" />
  <img alt="Simple repository architecture across SimpleCore, ShiftEngine, DropEngine and App." src="./assets/architecture-light.svg" width="840" />
</picture>

<p>
  <sub>
    <strong>Browse</strong> &nbsp;·&nbsp;
    <a href="Sources/SimpleCore/">SimpleCore</a> &nbsp;·&nbsp;
    <a href="Sources/ShiftEngine/">ShiftEngine</a> &nbsp;·&nbsp;
    <a href="Sources/DropEngine/">DropEngine</a> &nbsp;·&nbsp;
    <a href="App/">App</a> &nbsp;·&nbsp;
    <a href="Tests/">Tests</a>
  </sub>
</p>

## How it was built

Started in December 2026 targeting the App Store, tuning Shift's bitboard difficulty curve and Drop's 3-state anti-jam Bullet physics directly on a physical iPhone 17 alongside Claude and Antigravity.

## How to run

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="./assets/run-ios-dark.svg" />
  <source media="(prefers-color-scheme: light)" srcset="./assets/run-ios-light.svg" />
  <img alt="01 iOS App: run engine tests, configure team ID, and launch on iPhone." src="./assets/run-ios-light.svg" width="840" />
</picture>

```bash
git clone https://github.com/mtaibo/simple && cd simple && make test
```

```bash
make device
```

---

<sub>Part of <a href="https://www.migueltaibo.com">migueltaibo.com</a> &nbsp;·&nbsp; <a href="https://github.com/mtaibo">GitHub</a></sub>
