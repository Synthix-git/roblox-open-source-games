# Resources and exports

Core 0.1.0 uses lightweight resources, not an ESX or QBCore compatibility layer.
Resource code is ordinary strict Luau, with explicit server/client/shared mounts.

| Familiar FiveM concept | SYNMODE equivalent |
| --- | --- |
| Resource manifest | Table with `name`, semantic `version`, `dependencies`, `enabled`, `config`, `Init`, `Start`, `Stop` |
| Resource startup order | `Shared.Resources`, backed by deterministic dependency-ordered `Runtime` |
| Same-side export | `ctx:Export(name, callback)` during Init; `ctx:Call(resource, name, ...)` |
| Local event | `ctx:On(name, callback)` and `ctx:Emit(name, ...)` |
| Network event | Explicit `Core.Network:Register` endpoint with schema, token bucket and server authorization |
| Resource cleanup | `ctx.Cleanup:Add(connection/object/function)` and reverse-order Stop |

```luau
local Core = require(game:GetService("ServerScriptService").SYNMODECore)
local resources = Core.Shared.Resources.new()
resources:Register({
    name = "example", version = "0.1.0", config = {enabled = true},
    Init = function(ctx)
        ctx:Export("IsEnabled", function() return ctx.Config:IsEnabled("enabled") end)
    end,
})
assert(resources:Start())
print(resources:Call("example", "IsEnabled"))
resources:Stop()
```

Every resource declares the providers it calls in `dependencies`. Context calls
may resolve initialized dependencies during startup and while stopping; external
host calls require a running host. Server and client hosts are completely separate:
a client cannot resolve a server export or local event. Exports may return multiple
values and trusted same-side service objects. They are not serialization boundaries.

Hooks, exports, event callbacks, and cleanup functions must finish synchronously.
Use owned asynchronous tasks for real network/storage I/O. Registration closes at
startup; callbacks cannot alter registered lifecycle hooks. Disabled dependencies,
missing providers, cycles, startup errors and yielding hooks fail safely. Initialized
resources stop in reverse order; their subscriptions, exports and Cleanup scopes are
released even if a Stop hook fails. `Start` is single-use. Construct a new host for a
development reload; there is no automatic hot reload or production upgrade facility.

Local event names and export names are bounded to 64 bytes. Each host supports 64
event names, each resource 64 exports. Local events use ordered synchronous Signals;
errors are isolated. They are trusted code APIs, not player-authored commands. Never
wire a client-selected export name or arbitrary amount directly to server resources.

Put game resources in `games/<game>/resources`, game configuration alongside them,
and reusable mechanisms in `packages/synmode-core`. Item definitions, balances,
maps, jobs, abilities and rewards belong to the game. The framework demo shows the
pattern using safe in-memory profiles and a small resource-driven interaction.
