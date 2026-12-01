# roblox-open-source-games

Free, open-source Roblox games and educational resources by SYNMODE STUDIOS.

## Why this project exists

Over the years, I've built many games, systems and prototypes. Not all of them succeeded, but every project taught me something.

Rather than letting that work go to waste, I want to share it with other developers.

This repository is the beginning of an initiative by SYNMODE STUDIOS to make reusable systems, game projects and educational resources freely available.

Whether you're learning to code, building your first game or looking for a foundation for your next project, I hope something here helps you create what you love.

## Contents

| Path | What it is |
| --- | --- |
| [`packages/synmode-core`](packages/synmode-core/README.md) | SYNMODE Core 0.1.0: a reusable, strict-Luau game framework with zero dependencies. Resources and lifecycle, validated networking, rate limiting, profile data with session locks and migrations, inventory, economy, progression, interaction, client screens and notifications. |
| [`games/framework-demo`](games/framework-demo/README.md) | A small playable sample that uses only Core's public API: collect tokens, buy upgrades, save and reload a mock profile. |
| [`tests`](tests) | Core test suite (server specs plus a tiny harness). |
| [`docs`](docs) | API contracts: architecture, resources, data, networking, gameplay and UI. |

## Quick start

Requires [Rokit](https://github.com/rojo-rbx/rokit) (or Rojo 7.6.1 installed another way).

```powershell
rokit install
rojo build games/framework-demo/default.project.json -o build/SYNMODEFrameworkDemo.rbxlx
```

Open `build/SYNMODEFrameworkDemo.rbxlx` in Roblox Studio and press Play. Hold E at the terminal to collect a token.

Run the tests:

```powershell
rojo build core-tests.project.json -o build/SYNMODECoreTests.rbxlx
```

Open the place and press Play. Results print to Output and are stored in the `CoreTestStatus` and `CoreTestResults` attributes on `game`.

Static boundary check (Python 3.11+):

```powershell
python tools/check_core.py
```

## Using Core in your game

Map the three source folders from [`packages/synmode-core/default.project.json`](packages/synmode-core/default.project.json) into your Rojo project, then construct only the services you need. Nothing starts on `require`. See [`docs/core-architecture.md`](docs/core-architecture.md).

Persistence: the demo uses the in-memory `MockStore`. `RobloxStore` opens `TEST_<namespace>` in test mode and `LIVE_<namespace>` in live mode, so Studio testing never touches live player data. Read [`docs/core-data.md`](docs/core-data.md) before shipping.

## Status

Core is 0.x. Minor versions may change contracts. Pin the version you ship.

## License

[MIT](LICENSE)
