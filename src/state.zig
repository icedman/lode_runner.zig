const std = @import("std");
const game = @import("game");
const Yaml = @import("yaml").Yaml;
const lvl = @import("level.zig");

const engine = game.engine;
const settings_file = "./settings.txt";

const ArrayList = std.ArrayList;

var state_instance: GameState = .{};

pub fn readWordUnaligned(p: [*]const u8) u16 {
    return ((@as(u16, p[0]) << 0) |
        (@as(u16, p[1]) << 8));
}

pub fn writeWordUnaligned(p: [*]u8, word: u16) void {
    p[0] = @intCast(word & 0xFF);
    p[1] = @intCast((word >> 8) & 0xFF);
}

pub const GameState = struct {
    pub const WAIT = 0x10;
    pub const WAIT_NEXT = 0x11;
    pub const START_GAME = 0x21;
    pub const START_LEVEL = 0x22;
    pub const PAUSE = 0x30;
    pub const PLAYING = 0x40;
    pub const PLAYING_INTRO = 0x41;
    pub const PLAYING_DIED = 0x42;
    pub const GAME_WIN = 0x50;
    pub const GAME_OVER = 0x51;

    pub const SCENE_MENU = 0;
    pub const SCENE_GAME = 1;

    state: u8 = 0,
    scene: u8 = 0,

    level: u16 = 0,
    pack: u16 = 0,
    solved: [8]u16 = [_]u16{0} ** 8,
    loaded: bool = false,

    pub fn instance() *GameState {
        if (!state_instance.loaded) {
            state_instance.load() catch {};
        }
        return &state_instance;
    }

    pub fn newGame(self: *GameState) void {
        self.state = GameState.START_GAME;
    }

    pub fn gameWin(self: *GameState) void {
        self.state = GameState.GAME_WIN;
    }

    pub fn gameOver(self: *GameState) void {
        self.state = GameState.GAME_OVER;
    }

    pub fn load(self: *GameState) !void {
        if (self.loaded) return;

        const platform = &engine.instance().platform;
        const file = try platform.openFile(settings_file, 0);
        defer platform.closeFile(file);

        var buf = try ArrayList(u8).initCapacity(platform.allocator, 512);
        defer buf.deinit(platform.allocator);

        const sz = try platform.readFile(file, &buf);
        if (sz > 0) {
            self.pack = readWordUnaligned(@ptrCast(buf.items[0..]));
            self.level = readWordUnaligned(@ptrCast(buf.items[2..]));
            // std.debug.print("load {any}\n", .{buf.items});
        }

        self.loaded = true;
    }

    pub fn save(self: *GameState) !void {
        if (!self.loaded) return;

        const platform = &engine.instance().platform;
        const file = try platform.openFile(settings_file, 1);
        defer platform.closeFile(file);

        var buf = try ArrayList(u8).initCapacity(platform.allocator, 512);
        defer buf.deinit(platform.allocator);

        var tmp: [2]u8 = undefined;
        writeWordUnaligned(&tmp, self.pack);
        try buf.appendSlice(platform.allocator, tmp[0..]);
        writeWordUnaligned(&tmp, self.level);
        try buf.appendSlice(platform.allocator, tmp[0..]);

        const sz = try platform.writeFile(file, buf.items);
        _ = sz;
        // std.debug.print("saved {any} {}\n", .{buf.items, sz});
    }
};
