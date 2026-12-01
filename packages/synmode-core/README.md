# SYNMODE Core 0.1.0

Reusable Roblox mechanisms. Zero third-party runtime dependencies. Explicit server,
client and shared boundaries. This is an initial development release, not production
deployment approval. Game definitions, balancing, art and maps stay outside Core.

```luau
-- Server
local Core = require(game:GetService("ServerScriptService").SYNMODECore)
local resources = Core.Shared.Resources.new()
-- Client
local Client = require(game:GetService("ReplicatedStorage").SYNMODECoreClient)
local network = Client.Network.new()
```

Server public exports: `Shared`, `Data`, `Network`, `Inventory`, `Economy`,
`Interaction`, `Progression`. Shared exports: `Version`, `Runtime`, `Resources`,
`Cleanup`, `Signal`, `Table`, `Config`, `Logger`, `Validate`, `RateLimiter`.
Client exports: `Network`, `State`, `Screens`, `Notifications`. `InvokeSync`,
underscore fields and draft composition hooks are internal implementation APIs.

Mount the three source directories using `default.project.json`. Require has no
startup side effects. Construct selected services, inject definitions/adapters,
register resource manifests and start explicitly. No global singleton or automatic
discovery of arbitrary scripts. No client-selected server export dispatch.

Public contracts live in repository `docs/core-{architecture,resources,data,
networking,gameplay,ui}.md`. `games/framework-demo` uses public APIs only.

Metadata and `Shared.Version` are both 0.1.0. Until 1.0, minor versions may change
contracts; patches preserve documented signatures/behavior. Record each game's
approved version. No automatic deployment, hot reload or production migration.

Persistence requires an explicit adapter; demo uses MockStore only. Receipt
deduplication retains 128 entries, not permanent idempotency. Transactions are
atomic within one profile; cross-profile trades require another design. Scheduling,
player release and shutdown belong to the owning game resource. Read `core-data.md`
and run the test place before production use.
