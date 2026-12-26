const std = @import("std");
const builtin = @import("builtin");
const steam = @import("steam.zig");

const testing = std.testing;

test "zero app id disables steam and turns every call into a no-op" {
    steam.stopRehearsal();
    defer steam.stopRehearsal();
    try testing.expectEqual(steam.State.disabled, steam.init(0));
    try testing.expect(!steam.active());
    steam.pump();
    try testing.expect(!steam.restartIfNecessary(0));
    try testing.expect(!steam.isSteamDeck());
    try testing.expect(!steam.overlayOpen());
    try testing.expect(!steam.unlock("ach_none"));
    try testing.expect(!steam.isUnlocked("ach_none"));
    try testing.expect(!steam.setStatInt("stat_none", 42));
    try testing.expect(!steam.storeStats());
    steam.setPresence("status", "idle");
    try testing.expectEqual(steam.GlyphKind.unknown, steam.activeGlyphKind());
    try testing.expect(!steam.cloudEnabled());
    try testing.expect(!steam.cloudWrite("slot", "data"));
    var room: [8]u8 = undefined;
    try testing.expectEqual(steam.CloudReadResult.unavailable, steam.cloudRead("slot", &room));
    try testing.expect(!steam.cloudDelete("slot"));
    steam.shutdown();
}

test "missing steam library fails gracefully without crashing" {
    if (builtin.os.tag != .linux and builtin.os.tag != .macos and builtin.os.tag != .windows) return error.SkipZigTest;
    steam.stopRehearsal();
    defer steam.stopRehearsal();
    const state = steam.init(480);
    if (state == .active) {
        steam.shutdown();
        return error.SkipZigTest;
    }
    try testing.expectEqual(steam.State.unavailable, state);
    try testing.expect(!steam.active());
    steam.pump();
    try testing.expect(!steam.isSteamDeck());
    try testing.expect(!steam.overlayOpen());
    try testing.expect(!steam.unlock("ach_absent"));
    try testing.expect(!steam.setStatInt("stat_absent", 1));
    try testing.expect(!steam.storeStats());
    steam.shutdown();
    try testing.expectEqual(steam.State.disabled, steam.state());
}

test "rehearsal backend tracks achievements, stats, presence, deck, overlay and shutdown" {
    steam.rehearse();
    defer steam.stopRehearsal();
    try testing.expectEqual(steam.State.active, steam.init(480));
    try testing.expect(steam.active());

    try testing.expect(!steam.isUnlocked("first_step"));
    try testing.expect(steam.unlock("first_step"));
    try testing.expect(steam.isUnlocked("first_step"));
    try testing.expect(steam.unlock("first_step"));
    try testing.expect(!steam.unlock(""));

    try testing.expect(steam.setStatInt("contracts", 3));
    try testing.expectEqual(@as(?i32, 3), steam.fakeStatInt("contracts"));
    try testing.expect(steam.setStatInt("contracts", 7));
    try testing.expectEqual(@as(?i32, 7), steam.fakeStatInt("contracts"));
    try testing.expect(steam.storeStats());
    try testing.expectEqual(@as(u32, 1), steam.fakeStores());

    steam.setPresence("status", "in_hangar");
    try testing.expectEqualStrings("in_hangar", steam.fakePresence("status").?);
    steam.setPresence("status", "on_contract");
    try testing.expectEqualStrings("on_contract", steam.fakePresence("status").?);

    try testing.expect(!steam.isSteamDeck());
    steam.setFakeSteamDeck(true);
    try testing.expect(steam.isSteamDeck());
    try testing.expectEqual(steam.GlyphKind.steam_deck, steam.activeGlyphKind());
    steam.setFakeGlyphKind(.playstation);
    try testing.expectEqual(steam.GlyphKind.playstation, steam.activeGlyphKind());

    steam.setFakeOverlay(true);
    try testing.expect(!steam.overlayOpen());
    steam.pump();
    try testing.expect(steam.overlayOpen());
    try testing.expectEqual(@as(u32, 1), steam.fakePumps());
    steam.setFakeOverlay(false);
    steam.pump();
    try testing.expect(!steam.overlayOpen());

    try testing.expect(!steam.restartIfNecessary(480));
    steam.setFakeRestartNeeded(true);
    try testing.expect(steam.restartIfNecessary(480));
    try testing.expect(!steam.restartIfNecessary(0));

    steam.setFakeState(.unavailable);
    try testing.expect(!steam.active());
    try testing.expect(!steam.unlock("ignored"));
    steam.shutdown();
    try testing.expectEqual(@as(u32, 1), steam.fakeShutdowns());
    try testing.expectEqual(steam.State.disabled, steam.state());
}

test "rehearsal cloud storage supports write, read, damaged, no_space, disabled and delete" {
    steam.rehearse();
    defer steam.stopRehearsal();

    var room: [16]u8 = undefined;
    try testing.expectEqual(steam.CloudReadResult.missing, steam.cloudRead("slot-1", &room));
    try testing.expect(steam.cloudWrite("slot-1", "hello"));
    try testing.expectEqualStrings("hello", steam.fakeCloudBytes("slot-1").?);
    const read_back = steam.cloudRead("slot-1", &room);
    try testing.expectEqualStrings("hello", read_back.ok);

    var tiny: [2]u8 = undefined;
    try testing.expectEqual(steam.CloudReadResult.no_space, steam.cloudRead("slot-1", &tiny));

    steam.setFakeCloudDamaged("slot-1", true);
    try testing.expectEqual(steam.CloudReadResult.damaged, steam.cloudRead("slot-1", &room));

    steam.setFakeCloudEnabled(false);
    try testing.expect(!steam.cloudWrite("slot-2", "nope"));
    try testing.expectEqual(steam.CloudReadResult.unavailable, steam.cloudRead("slot-1", &room));
    try testing.expect(!steam.cloudDelete("slot-1"));

    steam.setFakeCloudEnabled(true);
    try testing.expect(steam.cloudDelete("slot-1"));
    try testing.expectEqual(steam.CloudReadResult.missing, steam.cloudRead("slot-1", &room));
}
