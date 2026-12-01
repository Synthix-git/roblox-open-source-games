# Core data persistence

`ServerScriptService.SYNMODECore.Data` is a dependency-free, explicitly started profile service. Requiring it does not connect events, start loops, open a DataStore, or bind shutdown. The default demo uses `Data.MockStore.new()`; there is no default live adapter.

## Public contract

```luau
local Data = require(game:GetService("ServerScriptService").SYNMODECore.Data)
local service = Data.new({
    store = Data.MockStore.new(),
    sessionId = "unique-server-process-id",
    schemaVersion = 1,
    defaults = { coins = 0, inventory = {} },
    leaseSeconds = 120,
    autosaveSeconds = 40,
    clock = os.time,
})
local profile, loadError = service:Load("User_123")
if profile then
    local updated, updateError = profile:Update(function(draft)
        draft.coins += 10
    end)
    local saved, saveError = profile:Save()
    local released, releaseError = profile:Release()
end
```

- `Data.new(config)` validates configuration and returns an idle service. Required: injected `store`, globally unique per-process `sessionId`, positive integer `schemaVersion`, serializable table `defaults`. Optional: `migrations`, UTC `clock`, positive `leaseSeconds` (default 120), `autosaveSeconds` (default lease/3, strictly below lease), shared Table serialization `limits`.
- `service:Load(key) -> (profile?, error?)` atomically acquires a lease and migrates existing data. Keys are nonempty valid UTF-8 strings at most 50 bytes. An already loaded/loading local key is rejected. Failed reads, malformed envelopes, migration failures, unexpired foreign locks, and newer schemas return errors; none creates a writable defaults profile.
- `profile:Snapshot() -> table` returns a deep copy, including after release. It is a snapshot of cached data, not confirmation that the lease remains owned.
- `profile:Update(function(draft)) -> (boolean, error?)` invokes the callback on an isolated copy and commits locally only after successful serialization validation. Callback returns are ignored. Errors, yields, concurrent operations, expired sessions, cycles, metatables, unsupported values, mixed/sparse tables, invalid UTF-8, nonfinite numbers, and exceeded limits reject the update. Mutation of a callback-retained draft cannot later modify the profile.
- `profile:Save() -> (boolean, error?)` saves cached data and renews the lease through UpdateAsync. It checks stored owner token, expiry, and exact revision before writing. A rejected session fence permanently disables that handle. A transport failure retains cached data and the handle until expiry; success is unknown until the next fenced operation.
- `profile:Release() -> (boolean, error?)` saves and removes its lease atomically. Confirmed success disables the handle. A transport failure retains recoverable state so callers may retry. If the write actually committed before its response failed, retry can report a lost fence; it never overwrites another owner.
- `profile:IsActive() -> boolean` checks cached state and local UTC expiry; it does not perform a network ownership check. Expired handles become permanently inactive.
- `service:Step(maxProfiles?) -> (boolean, {string})` saves/renews due profiles. Default limit 100; accepted range 1–10000. Oldest due profiles go first. Caller supplies its own scheduler, with intervals comfortably below lease expiry; no internal loops are created.
- `service:Close(maxProfiles?) -> (boolean, {string})` rejects new loads and attempts release for a bounded number of profiles. Calls may yield through the adapter. `false` and `close incomplete; retry Close` mean handles or in-flight loads remain. Retry while shutdown time allows. Expired/fenced handles cannot be saved. No implicit `BindToClose` exists; integration owns that binding and its deadline.

Constructors raise on programmer configuration errors. Profile operations return errors. Callback code, migrations, and custom adapter transforms must be synchronous and side-effect free except for their supplied draft. Yielding callbacks are detected and their coroutine is closed.

## Stored envelope and migrations

```luau
{
    formatVersion = 1,
    schemaVersion = 2,
    data = { coins = 10 },
    lease = { owner = "unique-server-process-id:1", expiresAt = 1790000120 },
    revision = 3,
}
```

Released envelopes omit `lease`. Schema/revision are finite safe nonnegative integers (schema starts at 1). A module-wide counter adds per-load fencing tokens to the caller's globally unique session ID. Never reuse server session IDs across processes. UTC clocks must be trustworthy and synchronized across servers; expiry locking cannot eliminate arbitrary clock skew. Lease duration must exceed scheduler delays, retry delays, and normal DataStore latency.

`migrations[v](defensiveCopy) -> nextDataTable` migrates version v to v+1. Every intermediate version must be present; thrown errors, yields, and invalid results cancel acquisition. Existing envelopes are cloned before migration. Transform replay starts from stored data again; no local profile state is mutated inside a transform. Migrations must be deterministic and have no external effects because UpdateAsync may invoke them repeatedly. Existing data is not silently reconciled with defaults. Defaults apply only to an atomically observed absent key. A migration is a persistence change; obtain owner authorization before applying it to production data.

All data and envelopes pass the shared Table validator. Default limits are depth 32, 10000 nodes, and 1000000 aggregate string bytes, including keys. Envelope metadata also consumes this budget. The validator is a conservative structural limit, not an exact JSON encoded byte estimator; remain well below Roblox's encoded size limit. This release does not implement user-ID metadata association, GDPR erasure automation, receipt processing, trades, cross-key transactions, backups, or recovery tooling. Use stable `User_<id>` keys and configure erasure separately before production deployment.

## Injected adapter contract

`store:UpdateAsync(key, transform) -> committedEnvelopeOrNil` may yield outside the transform. It must atomically pass the latest stored value to a synchronous transform, retry that transform on conflicts, cancel without mutation when it returns nil, and return an isolated copy of the committed value. It raises on transport failure. Never treat a failed request as proof that a write did not happen. The profile service makes one adapter call per operation; retry policy belongs to the adapter.

`Data.MockStore.new()` implements that contract in memory. `:Seed(key, value)` and `:Peek(key)` use defensive copies. `:FailNext(count=1)` injects pre-commit failures. `:RetryCallbacks(count=1)` replays the next call's transform against copies before its final commit. `Calls` counts adapter operations. `MockStore.Clock(initial=0)` returns `{now=()->number, advance=(nonnegativeSeconds)->()}`. It does not simulate real distributed concurrency, late network responses, or failures after commit; those require an injected specialized test adapter or live tests in a dedicated test universe.

## Explicit Roblox adapter

```luau
-- Explicit owner-authorized integration only; never used automatically by Core.
local adapter = Data.RobloxStore.new({
    namespace = "Players_v1",
    mode = "test", -- opens TEST_Players_v1; live opens LIVE_Players_v1
    attempts = 3,
    retryDelay = 0.5,
    maxElapsedSeconds = 10,
})
-- Live mode also requires allowLive = true. This flag is a technical safeguard,
-- not a substitute for owner permission to access production stores.
```

Namespace accepts ASCII letters, digits, `_`, `-`; the complete prefixed name must fit 50 bytes. Test/live prefixes cannot alias. Constructor explicitly opens the store inside pcall; require never does. Optional `dataStoreService`, `sleep`, and monotonic `clock` support isolated adapter tests. `UpdateAsync` checks its read/write request budget, bounds attempts (1–5), uses capped exponential waits outside transforms, and stops beginning retries after `maxElapsedSeconds` (at most 30). Roblox in-flight calls cannot be canceled, so this is a retry scheduling bound, not a hard network-call or shutdown deadline. Transform failures do not retry. No automatic background retry queue, infinite loops, or global service limit changes exist.

Transport failures after commit can cause a later fenced save to lose its revision fence; this intentionally stops that handle rather than risking stale overwrite. The caller must stop gameplay on lease loss, retain diagnostic errors, and allow safe reload/rejoin. An errored initial acquisition may hold a lease until expiry even though no profile was returned. Do not replace that error with defaults.

## Validation status

`tests/data/Data.spec.luau` covers contention, save/release/reload, defensive snapshots, missing load errors, sequential migration replay, schema rejection, migration rollback, lease expiry/stale owners, failed saves/releases, invalid/yielding updates, and bounded autosave. `tests/data/RobloxStore.spec.luau` uses an injected fake service; it never opens a real store. Execution evidence is reported by the root test runner. This document does not claim live DataStore verification.
