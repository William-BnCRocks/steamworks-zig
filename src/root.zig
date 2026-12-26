pub const steam = @import("steam.zig");
pub const bridge = @import("bridge.zig");

pub const CloudReadResult = steam.CloudReadResult;
pub const GlyphKind = steam.GlyphKind;
pub const State = steam.State;

pub const active = steam.active;
pub const activeGlyphKind = steam.activeGlyphKind;
pub const cloudDelete = steam.cloudDelete;
pub const cloudEnabled = steam.cloudEnabled;
pub const cloudRead = steam.cloudRead;
pub const cloudWrite = steam.cloudWrite;
pub const init = steam.init;
pub const isSteamDeck = steam.isSteamDeck;
pub const isUnlocked = steam.isUnlocked;
pub const overlayOpen = steam.overlayOpen;
pub const pump = steam.pump;
pub const rehearse = steam.rehearse;
pub const restartIfNecessary = steam.restartIfNecessary;
pub const setPresence = steam.setPresence;
pub const setStatInt = steam.setStatInt;
pub const shutdown = steam.shutdown;
pub const state = steam.state;
pub const stopRehearsal = steam.stopRehearsal;
pub const storeStats = steam.storeStats;
pub const unlock = steam.unlock;

test {
    _ = steam;
    _ = bridge;
    _ = @import("tests_steam.zig");
}
