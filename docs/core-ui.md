# Client state and UI

Mount `src/client` as the `ReplicatedStorage.SYNMODECoreClient` ModuleScript with its child ModuleScripts. Require that root and access `Network`, `State`, `Screens`, or `Notifications` to load a module on demand. Requiring the root creates no instances, connections, tasks, or player waits. These modules contain no game-specific presentation or authoritative gameplay logic.

## State

`State.new(initialSerializableTable)` creates a private state store. It also works in server engine tests; it imports only the shared table utility.

- `store:Get(key?)` returns a defensive copy of a field, or the whole table when omitted.
- `store:Snapshot()` returns a defensive copy of the whole table.
- `store:Set(key, value)` replaces a top-level field. A nil value removes that field.
- `store:Update(function(draft) ... end)` edits a private draft. Returning a table replaces the draft; returning nil commits draft mutations.
- `store:Subscribe(function(nextSnapshot, previousSnapshot) ... end)` returns an idempotent `connection:Disconnect()`. It does not call the subscriber immediately. Each listener receives separate defensive copies.
- `store:Destroy()` disconnects subscriptions and drops state. Repeated destruction is safe. Other operations then fail.

Values use shared `Table.validateSerializable` bounds: finite JSON-compatible values, string-key objects or dense arrays, no mixed keys, cycles, metatables, functions, Instances, or Roblox value types. Failed, yielding, or invalid updates roll back. Updaters and subscribers must finish synchronously. Updates cannot be nested or started from subscriber callbacks. Subscriber errors warn without blocking remaining listeners. Subscriptions are capped at 256. A subscriber disconnected before its turn is skipped; subscriptions added during dispatch start on the next change.

State is presentation storage. The server must validate client intents and own currency, inventory, damage, purchases, persistence, and progress. Showing a value here grants no authority.

## Screens

`Screens.new(playerGuiOrScreenGui)` requires a client and an explicit parent. Passing a PlayerGui creates an owned ScreenGui; passing a ScreenGui preserves its ownership and existing children. The supplied ScreenGui is configured with `CoreUISafeInsets`. Owned ScreenGuis use `ResetOnSpawn = false` and sibling Z-index behavior.

- `registry:Register(name, function(container, cleanup) ... end)` builds once and returns the created Frame. Add connections and disposable resources to the shared Cleanup passed to the builder. Builders must not yield or register another screen during registration. Failure releases resources and the frame.
- `registry:Open(name)` shows one registered screen, hiding the previous one, and returns its Frame.
- `registry:Close(name?)` hides the active screen; a supplied name closes only that screen.
- `registry:Destroy()` closes, restores focus, unbinds actions, disconnects input listeners, releases builders' resources, and destroys owned instances. Repeated calls are safe. Destroying the root UI also releases the registry.

Registry limit is 64 screens, each with a distinct name of 1–64 bytes. Containers are transparent centered frames, 96% wide and 94% high, capped at 1600×1200 with no minimum that could overflow a small viewport. Contents remain the builder's responsibility: use scale, constraints, scrolling, readable text, and touch targets of at least 44×44 pixels. Use `GuiButton.Activated` for mouse, touch, and gamepad. No visual theme is imposed.

Opening with gamepad input selects the first active, visible, selectable button. Switching to gamepad while open applies the same rule. B or Escape closes the active screen. The registry restores the prior valid focus when it still owns selection. Focus is shared engine state: applications with independently stacked modal systems should coordinate one active registry.

## Notifications

`Notifications.new(playerGuiOrScreenGui, maxVisible?)` requires a client and explicit parent. Default visible capacity is 3; valid capacities are integers from 1 to 8. ScreenGui ownership and safe inset rules match Screens.

`notices:Push(message, kind?, duration?)` returns an idempotent dismiss function. Message length is 1–512 bytes. Kind is `"info"` (default), `"success"`, `"warning"`, or `"error"`; it is exposed on the notification button's `Kind` attribute. Default duration is 5 seconds; finite durations from 0.1 to 60 seconds are accepted. Durations start when shown. Text is plain, with RichText disabled. Filter any player-authored text on the server before displaying it to other players.

At most 32 additional notices queue. Overflow drops the oldest queued notice. Visible notices retain their full durations. The responsive scrolling stack caps width at 420 pixels and keeps overflowing text reachable. Notices use a small neutral default appearance; this is infrastructure rather than an application theme. Mouse/touch/gamepad activation dismisses a notice. The module does not steal selection from an active screen.

`notices:Destroy()` cancels all scheduled expiry tasks, disconnects button connections, clears queued messages, and destroys owned UI. Destroying the root UI also releases the manager. There is no per-frame polling. Caller-owned ScreenGuis and unrelated siblings survive explicit manager destruction.

## Verification

`tests/ui/State.spec.luau` runs through the existing engine-native harness in server or client context. `tests/ui/ClientUI.spec.luau` returns early on the server and must be run with a client harness to exercise GUI Instances. It covers registry lifecycle and bounded visible notifications. Real client timing, gamepad focus/input, and phone/tablet/console visual inspection remain separate acceptance checks; a server run does not establish them.
