# steamworks-zig

Zero-dependency, pure-Zig (`0.17.1`) dynamic flat C-ABI Steamworks wrapper. Loads `steam_api64.dll`, `libsteam_api.so`, or `libsteam_api.dylib` at runtime with zero SDK headers or link flags required at build time, and falls back to clean no-ops when Steam is absent (web, mobile, CI, offline dev).

## Features
- Lifecycle: `init`, `pump` (with `ManualDispatch` overlay callback), `shutdown`, `restartIfNecessary`
- Achievements, stats, rich presence, Steam Deck detection, Steam Input glyph kind
- Steam Remote Storage helpers (`cloudEnabled`, `cloudWrite`, `cloudRead`, `cloudDelete`)
- Deterministic in-memory `rehearse()` fake backend for unit tests
- Optional zero-dependency `bridge.hooks(Host, app_id)` adapter for any host implementing `StoreHooks`

## Standalone Usage
```zig
const steamworks = @import("steamworks");

_ = steamworks.init(480);
defer steamworks.shutdown();
steamworks.pump();
_ = steamworks.unlock("first_win");
```

## Optional Host Bridge Usage
Any engine/host exposing `StoreHooks`, `StoreFrame`, `CloudRead`, and `GlyphSet` wires up in one line with zero engine dependency in `steamworks-zig`:
```zig
const steamworks = @import("steamworks");

try host.run(Device, &game, .{
    .title = "My Game",
    .app_slug = "my-game",
    .store = steamworks.bridge.hooks(host, 480),
}, &diag);
```

## Verify
```sh
zig fmt --check src build.zig
zig build test --summary all
```
