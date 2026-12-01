# Core networking v0.1.0

Networking uses one reliable RemoteEvent named `ReplicatedStorage.SYNMODECoreRemotes`. The server creates and owns it on first `Start`; a preexisting name causes an error. The client waits at most `timeout` seconds (default 10, maximum 60). Neither module yields during require. Keep the packages in ReplicatedStorage and ServerScriptService; Workspace streaming does not affect discovery.

## Server

```luau
local Network = require(game:GetService("ServerScriptService").SYNMODECore.Network)
local V = require(game:GetService("ReplicatedStorage").SYNMODECore).Validate
local network = Network.new()
network:Register("SelectSlot", {
    validate = V.object({slot = V.integer(1, 6)}),
    rate = {capacity = 3, refillPerSecond = 2},
    handler = function(player, payload)
        -- Check ownership, character state and other game rules here.
        -- The server determines outcomes from server-owned data.
    end,
})
network:DefineChannel("Selection", V.object({slot = V.integer(1, 6)}))
network:Start()
-- network:Send(player, "Selection", {slot = authoritativeSlot})
```

`Register(name, definition)` and `DefineChannel(name, schema)` assert invalid or duplicate configuration and require a stopped, non-destroyed instance. Register at most 64 endpoints and 64 channels. Names are 1–48 ASCII alphanumeric/underscore bytes, beginning with a letter. `enabled=false` disables an endpoint. Definitions are copied; changing the caller's definition later has no effect. Each endpoint requires an explicit token bucket. A separate per-player global bucket defaults to capacity 30, refill 15/second, and rejects traffic before payload traversal. Configure it with `globalRate`.

Packets have exactly `{v=1, name="EndpointName", payload=value}` as the sole remote argument. A nil payload omits the field and is accepted only by a schema that accepts nil. Unknown versions, names, extra fields/arguments, disabled endpoints, invalid values, and excessive traffic are silently dropped. Invalid traffic consumes tokens. No payload or internal error is echoed. `Send(player, channel, payload)` returns `(true, nil)` when transport succeeds or `(false, genericReason)`; it requires an active player and declared output schema. There is no broadcast API or RemoteFunction.

Handlers, schemas and client subscribers must finish synchronously. Handler/subscriber errors are contained and log only a generic message. Yielding handlers/subscribers are cancelled; effects performed before a yield cannot be rolled back. Perform authoritative transactions synchronously. If application code schedules external work, it owns cancellation, player-leave checks, request deduplication and transaction safety. Network rate limits do not provide business-rule authorization or deduplication. Latency can deliver stale intent: recheck server state at action time and send an authoritative state channel when correction is needed.

`Start`, `Stop`, and `Destroy` return nil. Start is idempotent; Stop disconnects and clears all player buckets and permits restart. Registrations and client subscriptions survive Stop. PlayerRemoving clears server buckets. Destroy is idempotent and terminal. The default server remote survives Stop to support clients and is destroyed only by Destroy. Existing clients must restart after the server transport is destroyed/recreated. No remote is automatically adopted or destroyed if not owned.

## Client

```luau
local network = require(game:GetService("ReplicatedStorage").SYNMODECoreClient.Network).new()
local disconnect = network:Subscribe("Selection", V.object({slot=V.integer(1,6)}), function(payload)
    -- Render validated server state.
end)
network:Start()
local sent, reason = network:Request("SelectSlot", {slot=1})
-- disconnect(); network:Destroy()
```

`Request` sends intent only and returns `(boolean, genericReason?)`; success means submission, not server acceptance. Subscribe allows one callback per channel and returns an idempotent disconnect closure. At most 64 subscriptions are retained. Client validation is a usability guard; the server independently applies all checks. A client never registers authoritative handlers.

## Validation and limits

`Validate.number(min,max)`, `integer(min,max)`, `string(maxBytes,minBytes?)`, `boolean()`, `literal(value)`, `optional(schema)`, `object(fields)`, and `array(schema,maxItems)` produce `(value) -> (boolean, reason?)` schemas. Object schemas reject unknown fields. Array schemas reject holes, dictionary/mixed keys and excess elements. String limits count UTF-8 bytes and reject malformed UTF-8. Numeric values must be finite. Prefer `Validate.check(schema,value,limits?)` at trust boundaries; it bounds the value before applying a schema and contains schema errors.

`Validate.serializable(value, limits?)` returns `(boolean, reason?)`. Defaults: maxDepth=8, maxNodes=256, maxStringBytes=1024, maxTotalBytes=8192. Node budgets include keys and values; total bytes estimate string bytes, eight bytes per number, one per boolean/nil. This is an application budget, not an exact Roblox packet size. Rejects cycles, metatables, mixed tables, sparse arrays, functions, Instances and all Roblox datatypes. Shared subtrees are counted on every occurrence. Schemas should specify tighter field/array bounds. Network limits are deliberately fixed; use IDs instead of Instances and resolve them against server-owned state.

`RateLimiter.new({capacity,refillPerSecond,clock?})` supports `Allow(key,cost?) -> boolean`, `Remove(key)`, `Clear()`, `Destroy()`. It refuses nonfinite clocks/costs and does not refill when time moves backwards. This generic helper retains keys until removed; Network keys only by verified active players and cleans them on leave/Stop.

## Dependency injection and verification

`Network.new({transport, ownsTransport=false, clock?, globalRate?})` accepts a server transport with methods `Connect(callback(player,...)) -> connection`, `ConnectRemoving(callback(player)) -> connection`, `IsPlayer(player) -> boolean`, `Send(player,packet)` and optional `Destroy()`. Connections expose `Disconnect()`. IsPlayer must identify trusted active players, never a client-provided identifier. A client transport exposes `Connect(callback(...))`, `Send(packet)` and optional Destroy. Only `ownsTransport=true` destroys an injected transport. Transport Send must consume/copy packets synchronously if it retains them; Roblox already serializes by value.

The dependency-free specs under `tests/network` return `function(t)` for the project's harness. They cover malformed envelopes, exact schema rejection, finite/range checks, bounded tables, bucket isolation/refill/cleanup, lifecycle, output recipients and channel policy. Fake-transport tests do not establish engine serialization, client/server replication, network latency or Studio behavior. Run actual raw RemoteEvent malformed/spam traffic, late join, two clients and disconnect scenarios in a disposable demo place before release.
