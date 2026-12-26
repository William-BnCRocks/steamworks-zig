const std = @import("std");
const steam = @import("steam.zig");

fn mapGlyph(comptime Glyph: type, kind: steam.GlyphKind) ?Glyph {
    return switch (kind) {
        .steam_deck => if (@hasField(Glyph, "handheld")) .handheld else if (@hasField(Glyph, "steam_deck")) .steam_deck else null,
        .playstation => if (@hasField(Glyph, "playstation")) .playstation else null,
        .xbox => if (@hasField(Glyph, "xbox")) .xbox else null,
        .unknown => if (steam.isSteamDeck())
            (if (@hasField(Glyph, "handheld")) .handheld else if (@hasField(Glyph, "steam_deck")) .steam_deck else null)
        else
            null,
    };
}

pub fn hooks(comptime Host: type, app_id: u32) Host.StoreHooks {
    const Adapter = struct {
        fn onInit(ctx: ?*anyopaque) void {
            const id: u32 = @truncate(@intFromPtr(ctx));
            _ = steam.init(id);
        }

        fn onPump(_: ?*anyopaque) Host.StoreFrame {
            steam.pump();
            return .{
                .overlay_open = steam.overlayOpen(),
                .glyph_override = if (steam.active()) mapGlyph(Host.GlyphSet, steam.activeGlyphKind()) else null,
            };
        }

        fn onShutdown(_: ?*anyopaque) void {
            steam.shutdown();
        }

        fn onCloudWrite(_: ?*anyopaque, key: []const u8, bytes: []const u8) bool {
            if (!steam.active()) return false;
            return steam.cloudWrite(key, bytes);
        }

        fn onCloudRead(_: ?*anyopaque, key: []const u8, room: []u8) Host.CloudRead {
            if (!steam.active()) return .unavailable;
            return switch (steam.cloudRead(key, room)) {
                .ok => |bytes| .{ .found = bytes },
                .missing => .missing,
                .unavailable => .unavailable,
                .damaged => .damaged,
                .no_space => .no_space,
            };
        }

        fn onCloudDelete(_: ?*anyopaque, key: []const u8) bool {
            if (!steam.active()) return false;
            return steam.cloudDelete(key);
        }
    };

    return .{
        .context = @ptrFromInt(app_id),
        .init = Adapter.onInit,
        .pump = Adapter.onPump,
        .shutdown = Adapter.onShutdown,
        .cloud_write = Adapter.onCloudWrite,
        .cloud_read = Adapter.onCloudRead,
        .cloud_delete = Adapter.onCloudDelete,
    };
}

test "bridge hooks connect to a duck-typed host store contract" {
    const MockHost = struct {
        pub const GlyphSet = enum { keyboard_mouse, xbox, playstation, handheld };
        pub const CloudRead = union(enum) { found: []u8, missing, unavailable, damaged, no_space };
        pub const StoreFrame = struct { overlay_open: bool = false, glyph_override: ?GlyphSet = null };
        pub const StoreHooks = struct {
            context: ?*anyopaque = null,
            init: ?*const fn (?*anyopaque) void = null,
            pump: ?*const fn (?*anyopaque) StoreFrame = null,
            shutdown: ?*const fn (?*anyopaque) void = null,
            cloud_write: ?*const fn (?*anyopaque, []const u8, []const u8) bool = null,
            cloud_read: ?*const fn (?*anyopaque, []const u8, []u8) CloudRead = null,
            cloud_delete: ?*const fn (?*anyopaque, []const u8) bool = null,
        };
    };

    steam.rehearse();
    defer steam.stopRehearsal();

    const h = hooks(MockHost, 480);
    h.init.?(h.context);
    try std.testing.expect(steam.active());

    steam.setFakeSteamDeck(true);
    steam.setFakeOverlay(true);
    const frame = h.pump.?(h.context);
    try std.testing.expect(frame.overlay_open);
    try std.testing.expectEqual(@as(?MockHost.GlyphSet, .handheld), frame.glyph_override);

    try std.testing.expect(h.cloud_write.?(h.context, "save-0", "payload"));
    var room: [16]u8 = undefined;
    const loaded = h.cloud_read.?(h.context, "save-0", &room);
    try std.testing.expectEqualStrings("payload", loaded.found);
    try std.testing.expect(h.cloud_delete.?(h.context, "save-0"));
    try std.testing.expectEqual(MockHost.CloudRead.missing, h.cloud_read.?(h.context, "save-0", &room));

    h.shutdown.?(h.context);
    try std.testing.expectEqual(steam.State.disabled, steam.state());
}
