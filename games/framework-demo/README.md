# Public-API framework demo

Game resources:

- `profiles`: injected MockStore, load/release, renewal and save/reload exports.
- `sandbox`: game-owned definitions, starter transaction, purchases, upgrades and terminal.
- `network`: exact schemas, rate limits, authorized actions and private state snapshots.

Client uses Core screens, notifications, state and networking. Terminal appears
at `(28, 0, 22)` during play. Hold E to collect a token. Dashboard buys tokens,
upgrades rank and reloads the mock profile. Requests contain only action names;
amounts/prices stay on the server. Mock data survives respawn and reload within
one play session; stopping resets it. No game-specific rules belong to this demo.

`server/Config.luau` owns definitions and feature toggles. `Enabled=false` disables
the demo bootstrap. `EnableSandbox=false` omits sandbox/network resources. Core
remains available. The bootstrap flag replicates through the shared package root.

From the repository root, with installed/pinned Rojo 7.6.1:

```powershell
python tools/check_core.py
rojo build core-tests.project.json -o build/SYNMODECoreTests.rbxlx
rojo build games/framework-demo/default.project.json -o build/SYNMODEFrameworkDemo.rbxlx
rojo build packages/synmode-core/default.project.json -o build/SYNMODECore.rbxlx
```

Open test place and Play: runner reports Output and server attributes
`CoreTestResults`/`CoreTestStatus`. Demo includes test library without auto-running
it. Server command: `require(game:GetService("ServerScriptService").SYNMODETests).Run()`.
Client UI specs require a client-side harness; server intentionally omits them.
