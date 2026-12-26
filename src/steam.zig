const std = @import("std");
const builtin = @import("builtin");

pub const State = enum { disabled, unavailable, active };
pub const GlyphKind = enum { unknown, xbox, playstation, steam_deck };

pub const CloudReadResult = union(enum) {
    unavailable,
    missing,
    ok: []u8,
    no_space,
    damaged,
};

const on_page = builtin.cpu.arch.isWasm() and builtin.os.tag == .freestanding;
const is_android = builtin.abi.isAndroid();
const is_desktop = !on_page and !is_android and (builtin.os.tag == .windows or builtin.os.tag == .linux or builtin.os.tag == .macos);
const has_fake = is_desktop or builtin.is_test;

const library_name: [:0]const u8 = switch (builtin.os.tag) {
    .windows => "steam_api64.dll",
    .linux => "libsteam_api.so",
    .macos => "libsteam_api.dylib",
    else => "",
};

const CALLBACK_GAME_OVERLAY_ACTIVATED: i32 = 331;
const CALLBACK_STEAM_API_CALL_COMPLETED: i32 = 703;
const INIT_RESULT_OK: c_int = 0;

const INPUT_TYPE_XBOX_360: c_int = 2;
const INPUT_TYPE_XBOX_ONE: c_int = 3;
const INPUT_TYPE_PS3: c_int = 4;
const INPUT_TYPE_PS4: c_int = 5;
const INPUT_TYPE_PS5: c_int = 11;
const INPUT_TYPE_STEAM_DECK: c_int = 12;

const MAX_ID = 64;
const MAX_KEY = 64;
const MAX_PRESENCE_VAL = 128;
const MAX_ACHIEVEMENTS = 64;
const MAX_STATS = 64;
const MAX_PRESENCE = 16;
const MAX_CLOUD_FILES = 8;
const MAX_CLOUD_BYTES = 65536;

const CallbackMsg = extern struct {
    steam_user: i32,
    callback_id: i32,
    param: ?[*]const u8,
    param_size: i32,
};

const Library = if (!is_desktop) struct {
    fn open(_: [:0]const u8) ?@This() {
        return null;
    }
    fn lookup(_: *@This(), comptime _: type, _: [:0]const u8) ?*const anyopaque {
        return null;
    }
    fn close(_: *@This()) void {}
} else if (builtin.os.tag == .windows) struct {
    handle: *anyopaque,

    extern "kernel32" fn LoadLibraryA(name: [*:0]const u8) callconv(.winapi) ?*anyopaque;
    extern "kernel32" fn GetProcAddress(module: *anyopaque, name: [*:0]const u8) callconv(.winapi) ?*anyopaque;
    extern "kernel32" fn FreeLibrary(module: *anyopaque) callconv(.winapi) i32;

    fn open(name: [:0]const u8) ?@This() {
        const handle = LoadLibraryA(name.ptr) orelse return null;
        return .{ .handle = handle };
    }

    fn lookup(self: *@This(), comptime T: type, name: [:0]const u8) ?T {
        const addr = GetProcAddress(self.handle, name.ptr) orelse return null;
        return @ptrCast(@alignCast(addr));
    }

    fn close(self: *@This()) void {
        _ = FreeLibrary(self.handle);
    }
} else struct {
    lib: std.DynLib,

    fn open(name: [:0]const u8) ?@This() {
        const lib = std.DynLib.openZ(name.ptr) catch return null;
        return .{ .lib = lib };
    }

    fn lookup(self: *@This(), comptime T: type, name: [:0]const u8) ?T {
        return self.lib.lookup(T, name);
    }

    fn close(self: *@This()) void {
        self.lib.close();
    }
};

const Api = struct {
    lib: Library,
    init_flat: ?*const fn (?*[1024]u8) callconv(.c) c_int = null,
    init_safe: ?*const fn () callconv(.c) bool = null,
    init_legacy: ?*const fn () callconv(.c) bool = null,
    shutdown: ?*const fn () callconv(.c) void = null,
    run_callbacks: ?*const fn () callconv(.c) void = null,
    restart_if_necessary: ?*const fn (u32) callconv(.c) bool = null,
    get_hsteam_pipe: ?*const fn () callconv(.c) i32 = null,
    manual_dispatch_init: ?*const fn () callconv(.c) void = null,
    manual_dispatch_run_frame: ?*const fn (i32) callconv(.c) void = null,
    manual_dispatch_get_next: ?*const fn (i32, *CallbackMsg) callconv(.c) bool = null,
    manual_dispatch_free_last: ?*const fn (i32) callconv(.c) void = null,
    utils_ptr: ?*anyopaque = null,
    is_steam_deck: ?*const fn (*anyopaque) callconv(.c) bool = null,
    is_overlay_enabled: ?*const fn (*anyopaque) callconv(.c) bool = null,
    user_stats_ptr: ?*anyopaque = null,
    set_achievement: ?*const fn (*anyopaque, [*:0]const u8) callconv(.c) bool = null,
    get_achievement: ?*const fn (*anyopaque, [*:0]const u8, *bool) callconv(.c) bool = null,
    set_stat_int32: ?*const fn (*anyopaque, [*:0]const u8, i32) callconv(.c) bool = null,
    store_stats: ?*const fn (*anyopaque) callconv(.c) bool = null,
    friends_ptr: ?*anyopaque = null,
    set_rich_presence: ?*const fn (*anyopaque, [*:0]const u8, [*:0]const u8) callconv(.c) bool = null,
    remote_storage_ptr: ?*anyopaque = null,
    cloud_enabled_account: ?*const fn (*anyopaque) callconv(.c) bool = null,
    cloud_enabled_app: ?*const fn (*anyopaque) callconv(.c) bool = null,
    file_exists: ?*const fn (*anyopaque, [*:0]const u8) callconv(.c) bool = null,
    get_file_size: ?*const fn (*anyopaque, [*:0]const u8) callconv(.c) i32 = null,
    file_write: ?*const fn (*anyopaque, [*:0]const u8, *const anyopaque, i32) callconv(.c) bool = null,
    file_read: ?*const fn (*anyopaque, [*:0]const u8, *anyopaque, i32) callconv(.c) i32 = null,
    file_delete: ?*const fn (*anyopaque, [*:0]const u8) callconv(.c) bool = null,
    steam_input_ptr: ?*anyopaque = null,
    input_init: ?*const fn (*anyopaque, bool) callconv(.c) bool = null,
    input_get_connected: ?*const fn (*anyopaque, *[16]u64) callconv(.c) c_int = null,
    input_get_type: ?*const fn (*anyopaque, u64) callconv(.c) c_int = null,
    manual_dispatch: bool = false,
};

const FakeAchievement = struct {
    id: [MAX_ID]u8 = @splat(0),
    len: usize = 0,
    unlocked: bool = false,
};

const FakeStat = struct {
    id: [MAX_ID]u8 = @splat(0),
    len: usize = 0,
    value: i32 = 0,
};

const FakePresence = struct {
    key: [MAX_KEY]u8 = @splat(0),
    key_len: usize = 0,
    value: [MAX_PRESENCE_VAL]u8 = @splat(0),
    value_len: usize = 0,
};

const FakeCloudFile = struct {
    key: [MAX_KEY]u8 = @splat(0),
    key_len: usize = 0,
    data: [MAX_CLOUD_BYTES]u8 = undefined,
    data_len: usize = 0,
    used: bool = false,
    damaged: bool = false,
};

const FakeBackend = struct {
    state: State = .active,
    overlay_open: bool = false,
    steam_deck: bool = false,
    glyph_kind: GlyphKind = .unknown,
    restart_needed: bool = false,
    cloud_enabled: bool = true,
    cloud_write_ok: bool = true,
    achievements: [MAX_ACHIEVEMENTS]FakeAchievement = @splat(.{}),
    achievement_count: usize = 0,
    stats: [MAX_STATS]FakeStat = @splat(.{}),
    stat_count: usize = 0,
    presence: [MAX_PRESENCE]FakePresence = @splat(.{}),
    presence_count: usize = 0,
    cloud: [MAX_CLOUD_FILES]FakeCloudFile = @splat(.{ .data = undefined }),
    pumps: u32 = 0,
    shutdowns: u32 = 0,
    stores: u32 = 0,
    cloud_writes: u32 = 0,
    cloud_deletes: u32 = 0,

    fn reset(self: *FakeBackend) void {
        self.state = .active;
        self.overlay_open = false;
        self.steam_deck = false;
        self.glyph_kind = .unknown;
        self.restart_needed = false;
        self.cloud_enabled = true;
        self.cloud_write_ok = true;
        self.achievement_count = 0;
        self.stat_count = 0;
        self.presence_count = 0;
        for (&self.cloud) |*entry| {
            entry.used = false;
            entry.damaged = false;
            entry.key_len = 0;
            entry.data_len = 0;
        }
        self.pumps = 0;
        self.shutdowns = 0;
        self.stores = 0;
        self.cloud_writes = 0;
        self.cloud_deletes = 0;
    }

    fn findAchievement(self: *FakeBackend, id: []const u8) ?*FakeAchievement {
        for (self.achievements[0..self.achievement_count]) |*entry| {
            if (std.mem.eql(u8, entry.id[0..entry.len], id)) return entry;
        }
        return null;
    }

    fn findStat(self: *FakeBackend, id: []const u8) ?*FakeStat {
        for (self.stats[0..self.stat_count]) |*entry| {
            if (std.mem.eql(u8, entry.id[0..entry.len], id)) return entry;
        }
        return null;
    }

    fn findPresence(self: *FakeBackend, key: []const u8) ?*FakePresence {
        for (self.presence[0..self.presence_count]) |*entry| {
            if (std.mem.eql(u8, entry.key[0..entry.key_len], key)) return entry;
        }
        return null;
    }

    fn findCloud(self: *FakeBackend, key: []const u8) ?*FakeCloudFile {
        for (&self.cloud) |*entry| {
            if (entry.used and std.mem.eql(u8, entry.key[0..entry.key_len], key)) return entry;
        }
        return null;
    }
};

var current_state: State = .disabled;
var current_app_id: u32 = 0;
var current_overlay: bool = false;
var api: ?Api = null;
var rehearsing: bool = false;
var fake: if (has_fake) FakeBackend else void = if (has_fake) .{} else {};

pub fn state() State {
    return current_state;
}

pub fn active() bool {
    return current_state == .active;
}

pub fn init(app_id: u32) State {
    if (app_id == 0) {
        current_state = .disabled;
        current_app_id = 0;
        current_overlay = false;
        return .disabled;
    }
    if (has_fake and rehearsing) {
        current_app_id = app_id;
        current_state = fake.state;
        current_overlay = if (current_state == .active) fake.overlay_open else false;
        return current_state;
    }
    if (!is_desktop) {
        current_state = .disabled;
        current_app_id = 0;
        current_overlay = false;
        return .disabled;
    }
    if (current_state == .active and current_app_id == app_id and api != null) return .active;
    if (api != null) shutdown();
    var loaded = loadApi() orelse {
        current_state = .unavailable;
        current_app_id = 0;
        return .unavailable;
    };
    const ok = blk: {
        if (loaded.init_flat) |f| {
            var err_buf: [1024]u8 = @splat(0);
            break :blk f(&err_buf) == INIT_RESULT_OK;
        }
        if (loaded.init_safe) |f| break :blk f();
        if (loaded.init_legacy) |f| break :blk f();
        break :blk false;
    };
    if (!ok) {
        loaded.lib.close();
        current_state = .unavailable;
        current_app_id = 0;
        return .unavailable;
    }
    resolveInterfaces(&loaded);
    if (loaded.steam_input_ptr) |ptr| {
        if (loaded.input_init) |f| _ = f(ptr, false);
    }
    if (loaded.manual_dispatch_init != null and loaded.get_hsteam_pipe != null and loaded.manual_dispatch_run_frame != null and loaded.manual_dispatch_get_next != null and loaded.manual_dispatch_free_last != null) {
        loaded.manual_dispatch_init.?();
        loaded.manual_dispatch = true;
    }
    api = loaded;
    current_app_id = app_id;
    current_overlay = false;
    current_state = .active;
    return .active;
}

pub fn pump() void {
    if (current_state != .active) return;
    if (has_fake and rehearsing) {
        fake.pumps += 1;
        current_overlay = fake.overlay_open;
        return;
    }
    if (!is_desktop) return;
    const loaded = &(api orelse return);
    if (loaded.manual_dispatch) {
        const pipe = loaded.get_hsteam_pipe.?();
        loaded.manual_dispatch_run_frame.?(pipe);
        var msg: CallbackMsg = undefined;
        while (loaded.manual_dispatch_get_next.?(pipe, &msg)) {
            defer loaded.manual_dispatch_free_last.?(pipe);
            if (msg.callback_id == CALLBACK_GAME_OVERLAY_ACTIVATED) {
                if (msg.param) |param| if (msg.param_size >= 1) {
                    current_overlay = param[0] != 0;
                };
            } else if (msg.callback_id == CALLBACK_STEAM_API_CALL_COMPLETED) {
                continue;
            }
        }
    } else if (loaded.run_callbacks) |f| {
        f();
    }
}

pub fn shutdown() void {
    if (has_fake and rehearsing) {
        fake.shutdowns += 1;
        current_state = .disabled;
        current_app_id = 0;
        current_overlay = false;
        return;
    }
    if (is_desktop) {
        if (api) |*loaded| {
            if (loaded.shutdown) |f| f();
            loaded.lib.close();
            api = null;
        }
    }
    current_state = .disabled;
    current_app_id = 0;
    current_overlay = false;
}

pub fn restartIfNecessary(app_id: u32) bool {
    if (app_id == 0) return false;
    if (has_fake and rehearsing) return fake.restart_needed;
    if (!is_desktop) return false;
    if (api) |*loaded| {
        if (loaded.restart_if_necessary) |f| return f(app_id);
        return false;
    }
    var lib = Library.open(library_name) orelse return false;
    defer lib.close();
    const restart = lib.lookup(*const fn (u32) callconv(.c) bool, "SteamAPI_RestartAppIfNecessary") orelse return false;
    return restart(app_id);
}

pub fn isSteamDeck() bool {
    if (current_state != .active) return false;
    if (has_fake and rehearsing) return fake.steam_deck;
    if (!is_desktop) return false;
    const loaded = &(api orelse return false);
    const ptr = loaded.utils_ptr orelse return false;
    const f = loaded.is_steam_deck orelse return false;
    return f(ptr);
}

pub fn overlayOpen() bool {
    if (current_state != .active) return false;
    return current_overlay;
}

pub fn unlock(id: [:0]const u8) bool {
    if (current_state != .active or id.len == 0) return false;
    if (has_fake and rehearsing) {
        if (id.len > MAX_ID) return false;
        if (fake.findAchievement(id)) |entry| {
            entry.unlocked = true;
            return true;
        }
        if (fake.achievement_count >= MAX_ACHIEVEMENTS) return false;
        const entry = &fake.achievements[fake.achievement_count];
        @memcpy(entry.id[0..id.len], id);
        entry.len = id.len;
        entry.unlocked = true;
        fake.achievement_count += 1;
        return true;
    }
    if (!is_desktop) return false;
    const loaded = &(api orelse return false);
    const ptr = loaded.user_stats_ptr orelse return false;
    const f = loaded.set_achievement orelse return false;
    return f(ptr, id.ptr);
}

pub fn isUnlocked(id: [:0]const u8) bool {
    if (current_state != .active or id.len == 0) return false;
    if (has_fake and rehearsing) {
        const entry = fake.findAchievement(id) orelse return false;
        return entry.unlocked;
    }
    if (!is_desktop) return false;
    const loaded = &(api orelse return false);
    const ptr = loaded.user_stats_ptr orelse return false;
    const f = loaded.get_achievement orelse return false;
    var unlocked: bool = false;
    if (!f(ptr, id.ptr, &unlocked)) return false;
    return unlocked;
}

pub fn setStatInt(id: [:0]const u8, value: i32) bool {
    if (current_state != .active or id.len == 0) return false;
    if (has_fake and rehearsing) {
        if (id.len > MAX_ID) return false;
        if (fake.findStat(id)) |entry| {
            entry.value = value;
            return true;
        }
        if (fake.stat_count >= MAX_STATS) return false;
        const entry = &fake.stats[fake.stat_count];
        @memcpy(entry.id[0..id.len], id);
        entry.len = id.len;
        entry.value = value;
        fake.stat_count += 1;
        return true;
    }
    if (!is_desktop) return false;
    const loaded = &(api orelse return false);
    const ptr = loaded.user_stats_ptr orelse return false;
    const f = loaded.set_stat_int32 orelse return false;
    return f(ptr, id.ptr, value);
}

pub fn storeStats() bool {
    if (current_state != .active) return false;
    if (has_fake and rehearsing) {
        fake.stores += 1;
        return true;
    }
    if (!is_desktop) return false;
    const loaded = &(api orelse return false);
    const ptr = loaded.user_stats_ptr orelse return false;
    const f = loaded.store_stats orelse return false;
    return f(ptr);
}

pub fn setPresence(key: [:0]const u8, value: [:0]const u8) void {
    if (current_state != .active or key.len == 0) return;
    if (has_fake and rehearsing) {
        if (key.len > MAX_KEY or value.len > MAX_PRESENCE_VAL) return;
        const entry = fake.findPresence(key) orelse blk: {
            if (fake.presence_count >= MAX_PRESENCE) return;
            const slot = &fake.presence[fake.presence_count];
            fake.presence_count += 1;
            @memcpy(slot.key[0..key.len], key);
            slot.key_len = key.len;
            break :blk slot;
        };
        @memcpy(entry.value[0..value.len], value);
        entry.value_len = value.len;
        return;
    }
    if (!is_desktop) return;
    const loaded = &(api orelse return);
    const ptr = loaded.friends_ptr orelse return;
    const f = loaded.set_rich_presence orelse return;
    _ = f(ptr, key.ptr, value.ptr);
}

pub fn activeGlyphKind() GlyphKind {
    if (current_state != .active) return .unknown;
    if (has_fake and rehearsing) {
        if (fake.glyph_kind != .unknown) return fake.glyph_kind;
        return if (fake.steam_deck) .steam_deck else .unknown;
    }
    if (!is_desktop) return .unknown;
    const loaded = &(api orelse return .unknown);
    if (isSteamDeck()) return .steam_deck;
    const ptr = loaded.steam_input_ptr orelse return .unknown;
    const get_conn = loaded.input_get_connected orelse return .unknown;
    const get_type = loaded.input_get_type orelse return .unknown;
    var handles: [16]u64 = @splat(0);
    const count = get_conn(ptr, &handles);
    if (count <= 0) return .unknown;
    return switch (get_type(ptr, handles[0])) {
        INPUT_TYPE_STEAM_DECK => .steam_deck,
        INPUT_TYPE_PS3, INPUT_TYPE_PS4, INPUT_TYPE_PS5 => .playstation,
        INPUT_TYPE_XBOX_360, INPUT_TYPE_XBOX_ONE => .xbox,
        else => .unknown,
    };
}

pub fn cloudEnabled() bool {
    if (current_state != .active) return false;
    if (has_fake and rehearsing) return fake.cloud_enabled;
    if (!is_desktop) return false;
    const loaded = &(api orelse return false);
    const ptr = loaded.remote_storage_ptr orelse return false;
    if (loaded.cloud_enabled_account) |f| if (!f(ptr)) return false;
    if (loaded.cloud_enabled_app) |f| if (!f(ptr)) return false;
    return true;
}

pub fn cloudWrite(key: []const u8, bytes: []const u8) bool {
    if (!cloudEnabled() or key.len == 0 or key.len > MAX_KEY) return false;
    if (has_fake and rehearsing) {
        fake.cloud_writes += 1;
        if (!fake.cloud_write_ok or bytes.len > MAX_CLOUD_BYTES) return false;
        const entry = fake.findCloud(key) orelse blk: {
            for (&fake.cloud) |*slot| {
                if (!slot.used) {
                    slot.used = true;
                    @memcpy(slot.key[0..key.len], key);
                    slot.key_len = key.len;
                    break :blk slot;
                }
            }
            return false;
        };
        @memcpy(entry.data[0..bytes.len], bytes);
        entry.data_len = bytes.len;
        entry.damaged = false;
        return true;
    }
    if (!is_desktop) return false;
    const loaded = &(api orelse return false);
    const ptr = loaded.remote_storage_ptr orelse return false;
    const f = loaded.file_write orelse return false;
    if (bytes.len > std.math.maxInt(i32)) return false;
    var key_z: [MAX_KEY + 1]u8 = undefined;
    const name = toSentinel(&key_z, key) orelse return false;
    return f(ptr, name, bytes.ptr, @intCast(bytes.len));
}

pub fn cloudRead(key: []const u8, room: []u8) CloudReadResult {
    if (!cloudEnabled() or key.len == 0 or key.len > MAX_KEY) return .unavailable;
    if (has_fake and rehearsing) {
        const entry = fake.findCloud(key) orelse return .missing;
        if (entry.damaged) return .damaged;
        if (entry.data_len > room.len) return .no_space;
        @memcpy(room[0..entry.data_len], entry.data[0..entry.data_len]);
        return .{ .ok = room[0..entry.data_len] };
    }
    if (!is_desktop) return .unavailable;
    const loaded = &(api orelse return .unavailable);
    const ptr = loaded.remote_storage_ptr orelse return .unavailable;
    const exists_fn = loaded.file_exists orelse return .unavailable;
    const size_fn = loaded.get_file_size orelse return .unavailable;
    const read_fn = loaded.file_read orelse return .unavailable;
    var key_z: [MAX_KEY + 1]u8 = undefined;
    const name = toSentinel(&key_z, key) orelse return .unavailable;
    if (!exists_fn(ptr, name)) return .missing;
    const size = size_fn(ptr, name);
    if (size < 0) return .damaged;
    const usize_len: usize = @intCast(size);
    if (usize_len > room.len) return .no_space;
    if (usize_len == 0) return .{ .ok = room[0..0] };
    const got = read_fn(ptr, name, room.ptr, size);
    if (got != size) return .damaged;
    return .{ .ok = room[0..usize_len] };
}

pub fn cloudDelete(key: []const u8) bool {
    if (!cloudEnabled() or key.len == 0 or key.len > MAX_KEY) return false;
    if (has_fake and rehearsing) {
        fake.cloud_deletes += 1;
        const entry = fake.findCloud(key) orelse return false;
        entry.used = false;
        entry.damaged = false;
        entry.key_len = 0;
        entry.data_len = 0;
        return true;
    }
    if (!is_desktop) return false;
    const loaded = &(api orelse return false);
    const ptr = loaded.remote_storage_ptr orelse return false;
    const f = loaded.file_delete orelse return false;
    var key_z: [MAX_KEY + 1]u8 = undefined;
    const name = toSentinel(&key_z, key) orelse return false;
    return f(ptr, name);
}

pub fn rehearse() void {
    if (!has_fake) return;
    if (is_desktop and api != null) shutdown();
    rehearsing = true;
    fake.reset();
    current_state = .active;
    current_app_id = 0;
    current_overlay = false;
}

pub fn stopRehearsal() void {
    if (!has_fake) return;
    rehearsing = false;
    current_state = .disabled;
    current_app_id = 0;
    current_overlay = false;
}

pub fn setFakeState(next: State) void {
    if (!has_fake or !rehearsing) return;
    fake.state = next;
    current_state = next;
    if (next != .active) current_overlay = false;
}

pub fn setFakeOverlay(open: bool) void {
    if (!has_fake or !rehearsing) return;
    fake.overlay_open = open;
}

pub fn setFakeSteamDeck(deck: bool) void {
    if (!has_fake or !rehearsing) return;
    fake.steam_deck = deck;
}

pub fn setFakeGlyphKind(kind: GlyphKind) void {
    if (!has_fake or !rehearsing) return;
    fake.glyph_kind = kind;
}

pub fn setFakeRestartNeeded(needed: bool) void {
    if (!has_fake or !rehearsing) return;
    fake.restart_needed = needed;
}

pub fn setFakeCloudEnabled(on: bool) void {
    if (!has_fake or !rehearsing) return;
    fake.cloud_enabled = on;
}

pub fn setFakeCloudWriteOk(on: bool) void {
    if (!has_fake or !rehearsing) return;
    fake.cloud_write_ok = on;
}

pub fn setFakeCloudDamaged(key: []const u8, damaged: bool) void {
    if (!has_fake or !rehearsing) return;
    const entry = fake.findCloud(key) orelse return;
    entry.damaged = damaged;
}

pub fn fakeStatInt(id: []const u8) ?i32 {
    if (!has_fake or !rehearsing) return null;
    const entry = fake.findStat(id) orelse return null;
    return entry.value;
}

pub fn fakePresence(key: []const u8) ?[]const u8 {
    if (!has_fake or !rehearsing) return null;
    const entry = fake.findPresence(key) orelse return null;
    return entry.value[0..entry.value_len];
}

pub fn fakePumps() u32 {
    if (!has_fake or !rehearsing) return 0;
    return fake.pumps;
}

pub fn fakeShutdowns() u32 {
    if (!has_fake or !rehearsing) return 0;
    return fake.shutdowns;
}

pub fn fakeStores() u32 {
    if (!has_fake or !rehearsing) return 0;
    return fake.stores;
}

pub fn fakeCloudBytes(key: []const u8) ?[]const u8 {
    if (!has_fake or !rehearsing) return null;
    const entry = fake.findCloud(key) orelse return null;
    return entry.data[0..entry.data_len];
}

pub fn fakeCloudWrites() u32 {
    if (!has_fake or !rehearsing) return 0;
    return fake.cloud_writes;
}

pub fn fakeCloudDeletes() u32 {
    if (!has_fake or !rehearsing) return 0;
    return fake.cloud_deletes;
}

fn toSentinel(buf: *[MAX_KEY + 1]u8, key: []const u8) ?[*:0]const u8 {
    if (key.len > MAX_KEY) return null;
    @memcpy(buf[0..key.len], key);
    buf[key.len] = 0;
    return buf[0..key.len :0].ptr;
}

fn loadApi() ?Api {
    if (!is_desktop) return null;
    var lib = Library.open(library_name) orelse return null;
    var loaded: Api = .{ .lib = lib };
    loaded.init_flat = lib.lookup(*const fn (?*[1024]u8) callconv(.c) c_int, "SteamAPI_InitFlat");
    loaded.init_safe = lib.lookup(*const fn () callconv(.c) bool, "SteamAPI_InitSafe");
    loaded.init_legacy = lib.lookup(*const fn () callconv(.c) bool, "SteamAPI_Init");
    if (loaded.init_flat == null and loaded.init_safe == null and loaded.init_legacy == null) {
        lib.close();
        return null;
    }
    loaded.shutdown = lib.lookup(*const fn () callconv(.c) void, "SteamAPI_Shutdown");
    loaded.run_callbacks = lib.lookup(*const fn () callconv(.c) void, "SteamAPI_RunCallbacks");
    loaded.restart_if_necessary = lib.lookup(*const fn (u32) callconv(.c) bool, "SteamAPI_RestartAppIfNecessary");
    loaded.get_hsteam_pipe = lib.lookup(*const fn () callconv(.c) i32, "SteamAPI_GetHSteamPipe");
    loaded.manual_dispatch_init = lib.lookup(*const fn () callconv(.c) void, "SteamAPI_ManualDispatch_Init");
    loaded.manual_dispatch_run_frame = lib.lookup(*const fn (i32) callconv(.c) void, "SteamAPI_ManualDispatch_RunFrame");
    loaded.manual_dispatch_get_next = lib.lookup(*const fn (i32, *CallbackMsg) callconv(.c) bool, "SteamAPI_ManualDispatch_GetNextCallback");
    loaded.manual_dispatch_free_last = lib.lookup(*const fn (i32) callconv(.c) void, "SteamAPI_ManualDispatch_FreeLastCallback");
    return loaded;
}

fn resolveInterfaces(loaded: *Api) void {
    const lib = &loaded.lib;
    if (lib.lookup(*const fn () callconv(.c) ?*anyopaque, "SteamAPI_SteamUtils_v010")) |get| {
        loaded.utils_ptr = get();
        loaded.is_steam_deck = lib.lookup(*const fn (*anyopaque) callconv(.c) bool, "SteamAPI_ISteamUtils_IsSteamRunningOnSteamDeck");
        loaded.is_overlay_enabled = lib.lookup(*const fn (*anyopaque) callconv(.c) bool, "SteamAPI_ISteamUtils_IsOverlayEnabled");
    }
    if (lib.lookup(*const fn () callconv(.c) ?*anyopaque, "SteamAPI_SteamUserStats_v013") orelse lib.lookup(*const fn () callconv(.c) ?*anyopaque, "SteamAPI_SteamUserStats_v012")) |get| {
        loaded.user_stats_ptr = get();
        loaded.set_achievement = lib.lookup(*const fn (*anyopaque, [*:0]const u8) callconv(.c) bool, "SteamAPI_ISteamUserStats_SetAchievement");
        loaded.get_achievement = lib.lookup(*const fn (*anyopaque, [*:0]const u8, *bool) callconv(.c) bool, "SteamAPI_ISteamUserStats_GetAchievement");
        loaded.set_stat_int32 = lib.lookup(*const fn (*anyopaque, [*:0]const u8, i32) callconv(.c) bool, "SteamAPI_ISteamUserStats_SetStatInt32");
        loaded.store_stats = lib.lookup(*const fn (*anyopaque) callconv(.c) bool, "SteamAPI_ISteamUserStats_StoreStats");
    }
    if (lib.lookup(*const fn () callconv(.c) ?*anyopaque, "SteamAPI_SteamFriends_v017") orelse lib.lookup(*const fn () callconv(.c) ?*anyopaque, "SteamAPI_SteamFriends_v018")) |get| {
        loaded.friends_ptr = get();
        loaded.set_rich_presence = lib.lookup(*const fn (*anyopaque, [*:0]const u8, [*:0]const u8) callconv(.c) bool, "SteamAPI_ISteamFriends_SetRichPresence");
    }
    if (lib.lookup(*const fn () callconv(.c) ?*anyopaque, "SteamAPI_SteamRemoteStorage_v016")) |get| {
        loaded.remote_storage_ptr = get();
        loaded.cloud_enabled_account = lib.lookup(*const fn (*anyopaque) callconv(.c) bool, "SteamAPI_ISteamRemoteStorage_IsCloudEnabledForAccount");
        loaded.cloud_enabled_app = lib.lookup(*const fn (*anyopaque) callconv(.c) bool, "SteamAPI_ISteamRemoteStorage_IsCloudEnabledForApp");
        loaded.file_exists = lib.lookup(*const fn (*anyopaque, [*:0]const u8) callconv(.c) bool, "SteamAPI_ISteamRemoteStorage_FileExists");
        loaded.get_file_size = lib.lookup(*const fn (*anyopaque, [*:0]const u8) callconv(.c) i32, "SteamAPI_ISteamRemoteStorage_GetFileSize");
        loaded.file_write = lib.lookup(*const fn (*anyopaque, [*:0]const u8, *const anyopaque, i32) callconv(.c) bool, "SteamAPI_ISteamRemoteStorage_FileWrite");
        loaded.file_read = lib.lookup(*const fn (*anyopaque, [*:0]const u8, *anyopaque, i32) callconv(.c) i32, "SteamAPI_ISteamRemoteStorage_FileRead");
        loaded.file_delete = lib.lookup(*const fn (*anyopaque, [*:0]const u8) callconv(.c) bool, "SteamAPI_ISteamRemoteStorage_FileDelete");
    }
    if (lib.lookup(*const fn () callconv(.c) ?*anyopaque, "SteamAPI_SteamInput_v006")) |get| {
        loaded.steam_input_ptr = get();
        loaded.input_init = lib.lookup(*const fn (*anyopaque, bool) callconv(.c) bool, "SteamAPI_ISteamInput_Init");
        loaded.input_get_connected = lib.lookup(*const fn (*anyopaque, *[16]u64) callconv(.c) c_int, "SteamAPI_ISteamInput_GetConnectedControllers");
        loaded.input_get_type = lib.lookup(*const fn (*anyopaque, u64) callconv(.c) c_int, "SteamAPI_ISteamInput_GetInputTypeForHandle");
    }
}
