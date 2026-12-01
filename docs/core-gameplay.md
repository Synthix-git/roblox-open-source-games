# Optional server gameplay modules

Require modules from `ServerScriptService.SYNMODECore` using its lazy exports. Requiring a module or constructing a service creates no Instances, connections, loops, stores, or automatic gameplay. Configuration supplies all item definitions, currencies, limits, prices, and progression rules.

These APIs are server-only. They accept active Data profiles exposing `IsActive()`, isolated `Snapshot()`, and atomic synchronous `Update(callback)`. Mutations return `(success: boolean, error: string?)`. A rejected operation leaves profile data unchanged. Data persistence still requires the Data service's save lifecycle. Tests use an in-memory implementation of this profile contract.

Recommended initial profile data:

```luau
{ inventory = {}, balances = {}, economyReceipts = {}, progression = {} }
```

Fields are also initialized lazily. Preserve these fields across schema migrations. Removing definitions while profiles still contain those IDs requires an explicit migration. Unknown persisted item/currency IDs and corrupt balances are rejected rather than silently discarded.

## Inventory

```luau
local inventory = Core.Inventory.new({
	definitions = ItemDefinitions, -- {[id]: {maxStack: positive integer, weight: finite nonnegative number}}
	maxSlots = InventorySlotLimit,
	maxWeight = InventoryWeightLimit,
})

inventory:Add(profile, itemId, positiveIntegerCount)
inventory:Remove(profile, itemId, positiveIntegerCount)
local count = inventory:Count(profile, itemId)
local items = inventory:Snapshot(profile)
```

`data.inventory` is an ID-to-count dictionary. One nonzero ID occupies one slot; `maxStack` caps that ID's total count. Zero counts are removed. Limits apply to the final inventory, so a transaction can replace an item in a full inventory. Weights are per unit. Fractional weights may have normal floating point rounding; use integral weight units when exact capacity thresholds matter. Snapshot results are isolated copies.

Definitions and `maxSlots` are capped at 512. Integer values must be finite and within JavaScript/Luau's exact integer range, `9007199254740991`. Negative, fractional, zero, NaN, and infinite operation counts are rejected.

## Economy

```luau
local economy = Core.Economy.new({
	currencies = CurrencyDefinitions, -- {[id]: {maxBalance: nonnegative safe integer}}
	inventory = inventory, -- optional when transactions have no item deltas
})

economy:Credit(profile, currencyId, positiveIntegerAmount)
economy:Debit(profile, currencyId, positiveIntegerAmount)
economy:Transaction(profile, {
	id = serverReceiptId,
	currencies = TrustedOffer.currencyDeltas,
	items = TrustedOffer.itemDeltas,
})
```

Currency and item deltas are signed nonzero safe integers. Every transaction uses one `profile:Update`, including affordability, capacity, every delta, and its receipt. An insufficient balance, overflow, unknown ID, or capacity rejection rolls everything back. There are at most 128 currency definitions and 640 combined deltas. `Credit` and `Debit` have no receipt and must not be retried blindly after an unknown external outcome.

`data.balances` contains nonnegative currency balances. `data.economyReceipts` retains the latest **128 successful transaction receipts**, shared with progression. Exact replay of a retained ID and payload returns success without applying deltas again. Reusing an ID with different deltas or another operation context fails with `receipt conflict`. Failed transactions do not consume an ID. After eviction, an old ID can execute again. This bounded history is **not** a permanent purchase ledger and must not implement Robux `ProcessReceipt` fulfillment.

The game must authorize intents, select server-owned offers and prices, and allocate IDs with meaningful retry semantics. Never pass arbitrary client delta tables or amounts into these APIs. These modules create no remotes.

## Progression

```luau
local progression = Core.Progression.new({
	tracks = TrackDefinitions, -- {[id]: {currency: currencyId, costs: {costForLevel1, ...}, maxLevel: integer}}
}, economy)

progression:Upgrade(profile, trackId, serverReceiptId) -- receipt ID is optional
```

`data.progression[trackId]` is the current level, starting at zero. Each positive integer cost purchases exactly one next level. One update spends the configured currency and advances the level. Insufficient currency and capped tracks leave both unchanged. Tracks are capped at 128, with at most 10,000 levels each. No progression balancing or rewards are supplied by Core.

A retained receipt ID replay for the same track succeeds without buying another level, including after the level cap has been reached. The same ID used for a different track or an economy operation is rejected. Omitting the ID performs a new upgrade on every call.

`Inventory:ApplyDraft`, `Economy:ApplyDraft`, and `Economy:FindReceipt` are internal composition hooks. They operate on an already isolated draft and do not commit a profile themselves. Game code should normally call the public profile-taking operations.

Progression currently also validates track currency IDs against the injected Economy instance's internal `_currencies` definitions. Inject a Core Economy instance; arbitrary economy adapters are not a supported interface in v0.1.0.

## Interaction

```luau
local interactions = Core.Interaction.new()
interactions:Register(interactionId, anchoredServerPart, {
	maxDistance = InteractionDistance,
	cooldown = InteractionCooldown, -- finite, at least 0.05 seconds
	enabled = function(player) return GameRules:CanInteract(player) end, -- optional boolean or function
	lineOfSight = true, -- optional
	callback = function(player, id)
		return GameActions:PerformInteraction(player, id)
	end,
})
interactions:Try(player, interactionId)
local prompt = interactions:BindPrompt(interactionId, {
	actionText = "Interact",
	objectText = "",
	holdDuration = 0,
})
interactions:Destroy()
```

Register requires an existing live Workspace BasePart and allows at most 512 unique IDs. The first registration connects player-leave cleanup. The default actor resolver requires an actual connected Player with a live Workspace character, Humanoid, and HumanoidRootPart. Every attempt checks alive/active state, finite positions, actual server distance, enabled rules, any bound prompt's server `Enabled`, cooldown, and configured server raycast line of sight. Targets should be anchored or have trusted server-controlled physics. Server-observed proximity alone does not validate how a character travelled there.

Eligibility callbacks, actor resolvers, clocks, and action callbacks must not yield. A callback returning `nil` or `true` succeeds; `false, reason`, an error, or a yield fails. An attempted action consumes cooldown even when its callback rejects or fails, protecting expensive work. Disabled, dead, out-of-range, and blocked attempts cannot execute the action. Actions grant nothing automatically; use the gameplay APIs inside an authorized server action.

Prompt hold duration is presentation configuration, not a server proof of elapsed hold time. A game requiring a timed hold mechanic must validate that separate server state. Keep all callback side effects atomic as appropriate; an error after an external side effect cannot undo that effect.

`new({clock = clockFn, resolveActor = actorFn})` supports trusted server testing. The resolver returns `{position: Vector3, alive: boolean, active: boolean, character: Model?}`. This injection is never client configuration. `RemovePlayer(player)` clears an actor's cooldown state; actual PlayerRemoving invokes it automatically. `Destroy()` disconnects owned connections, destroys owned prompts, and clears references without destroying registered world parts.

## Verification

`tests/gameplay` covers invalid counts, stack/slot/weight caps, isolated snapshots, inactive/corrupt profiles, atomic purchases and item swaps, receipt conflicts and eviction bounds, progression replay and caps, interaction distance/disabled/alive/cooldown checks, prompt disable, destruction, nonfinite positions, callback errors/yields, and server raycast occlusion. Run these through the repository's engine-native test runner in server context. A live multi-client interaction smoke test remains separate from unit execution.
