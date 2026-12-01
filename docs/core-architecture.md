# SYNMODE Core architecture

Core version: **0.1.0**. Zero third-party dependencies. Reusable modules contain no game-specific identifiers or automatic startup effects.

## Mounts and ownership

| Files | DataModel mount | Owner |
| --- | --- | --- |
| `packages/synmode-core/src/shared/init.luau` and siblings | `ReplicatedStorage.SYNMODECore` ModuleScript with children | Foundation lead; Validate and RateLimiter belong to networking |
| `packages/synmode-core/src/server/init.luau` and siblings | `ServerScriptService.SYNMODECore` ModuleScript with children | Foundation lead owns init; specialists own their modules |
| `packages/synmode-core/src/client/init.luau` and siblings | `ReplicatedStorage.SYNMODECoreClient` ModuleScript with children | UI specialist |
| `tests/init.luau`, `tests/Harness.luau`, test folders | `ServerScriptService.SYNMODETests` | Director owns runner; specialists own folder specs |
| `games/framework-demo`, project descriptors, build tools | Isolated demonstration place | Director |

Shared modules never import server or client code. Server/client APIs are explicit imports. Requiring a package does not connect events, create instances, start loops, or access persistent stores. The server index exposes `.Shared` and lazily requires a named child ModuleScript on first property access; missing exports raise an error.

## Foundation API

- `Shared.Version`: string `0.1.0`.
- `Shared.Resources.new()`: lightweight resource manifests, declared dependencies, scoped same-realm exports, local events and owned cleanup. See `core-resources.md`; server/client hosts are separate.
- `Runtime.new(context?)`: creates an idle runtime. `:Register(name: string, service: table, dependencies: {string}?)` returns the runtime and is allowed only before startup. Names are unique. `:Get(name)` returns the registered service or nil. `:GetState()` returns `Idle`, `Starting`, `Running`, `Stopping`, `Stopped`, or `Failed`.
- `runtime:Start() -> (boolean, string?)`: validates missing dependencies and cycles before hooks run; topologically sorts by lexical service and dependency names; invokes every `service:Init(context, runtime)` before any `service:Start(context, runtime)`. Hooks are optional, synchronous, and must not yield. On failure, invokes `Stop` for all initialized services in reverse order, including the service whose Init failed. The runtime is single-use.
- `runtime:Stop() -> (boolean, {string})`: reverse-order Stop, isolates errors, idempotent. A previously failed startup remains Failed. Hooks receive the same context and runtime. Shutdown never prevents later services from releasing resources.
- `Cleanup.new()`: `:Add(item, methodName?) -> item` accepts a function, connection, Instance, or object with Destroy/Disconnect (or explicit named method). `:Clean() -> {string}` releases in reverse registration order and isolates errors. `:Destroy()` performs a terminal Clean; later Add calls immediately release the item.
- `Signal.new()`: `:Connect(callback)` returns `{Connected: boolean, Disconnect: () -> ()}`; `:Once(callback)` disconnects before invocation; `:Fire(...)` synchronously dispatches in connection order over a snapshot; new listeners wait for the next Fire, disconnected listeners are skipped. Errors warn and do not stop later listeners. `:Destroy()` disconnects all; Connect after destruction raises. Listeners must not yield.
- `Table.copy(value) -> any`: deep copy of primitive/table data; rejects cycles, metatables, and unsupported values. Shared subtable identity is preserved.
- `Table.validateSerializable(value, limits?) -> (boolean, string?)`: permits booleans, finite numbers, strings, dense positive integer arrays, and string dictionaries. Rejects cycles, metatables, sparse/mixed tables, and unsupported values. Limits default to `{maxDepth=32,maxNodes=10000,maxStringBytes=1000000}`. Nil is allowed at root only. Counts table keys and values toward node/string limits. Empty tables are valid.
- `Config.new(defaults, overrides?)`: top-level overrides, copied and serializability-checked; `:Get(key)` returns a defensive copy; `:IsEnabled(key)` is true only for boolean true; `:Snapshot()` returns a defensive copy. No global mutable configuration.
- `Logger.new(scope, sink?)`: `:Debug/:Info/:Warn/:Error(message, fields?)`. Sink receives `(level, scope, message, copiedFields)`. Default sink prints Debug/Info and warns Warn/Error. No persistent logging or telemetry. Caller must omit secrets and personal information.

## Specialist contracts

Networking owns `shared/Validate.luau`, `shared/RateLimiter.luau` and its server/client modules. Persistence owns server data modules. Gameplay/UI modules consume shared exports and receive server dependencies through constructors; they must not rely on an implicitly running runtime. Specialist module constructors and return/error schemas must be documented alongside their implementation before consumers integrate.

All specs return `function(t)` and use `t.test(name, fn)`, `t.equal(actual, expected, message?)`, `t.truthy(value, message?)`, `t.raises(callback, message?)`, and optional `t.deepEqual`. Tests must use real module behavior, and must not touch production stores. The installed Rojo 7.6.1 binary builds clean places without downloads. A successful place build proves structure and source embedding only, not Luau execution or Studio correctness.

## Lifecycle and performance boundaries

Core has no polling loops or per-frame callbacks. Runtime startup visits each registered service/dependency once after lexical sorting; Stop visits initialized services once in reverse order. Lifecycle hooks and signal listeners are synchronous; the internal `InvokeSync` boundary resumes each callback once and closes any suspended coroutine, reporting a yielding callback as an error. Long-running work belongs in game-owned tasks whose cancellation is registered with Cleanup. Services must not recursively call Start or Stop from their hooks.

Cleanup releases its detached registration snapshot, so reentrant Clean calls do not duplicate releases; registrations made during Clean are immediately released. Signal dispatch copies its current listener list once; disconnection removes listeners immediately and new listeners wait for the next dispatch. Signal owners must Destroy their signals and callers must Disconnect subscriptions when their scope ends.

Serialization walks at most the configured node/depth/string budgets, rejecting malformed values early. Table.copy independently caps depth at 64 and visited nodes at 100000 to avoid unbounded recursive copies, while preserving repeated subtable identity. Applications should keep snapshots small and send deltas for frequent updates. No framework module schedules recurring tasks or reads production data automatically.

## Acceptance and boundaries

Core installs into another game by mounting its three package roots. Demo explicitly constructs and starts selected services. Startup failure rolls back resources, server state remains authoritative, public snapshots are defensive copies, client input is bounded and validated, and persistent operations use explicit injected adapters. The demo must remain isolated from existing prototypes. Existing AI configuration and documents remain intact.

Static checks, Rojo builds, executable unit tests, live Studio connection, multiplayer scenarios, and visual QA are reported separately. No production publish, store mutation, dependency install, or external asset import is part of this framework task.
