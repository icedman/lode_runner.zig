const std = @import("std");
const runner = @import("runner.zig");
const guard = @import("guard.zig");
const types = @import("types.zig");
const anim = @import("anim.zig");
const state = @import("state.zig");
const Allocator = std.mem.Allocator;

const game = @import("game");
const Sound = game.sound.Sound;

const Runner = runner.Runner;
const Enemies = guard.Enemies;
const Anim = anim.Anim;
const Tile = types.Tile;

pub const LEVEL_COLUMNS = types.NO_OF_TILES_X;
pub const LEVEL_ROWS = types.NO_OF_TILES_Y;

var introSfx: Sound = .{};
var outroSfx: Sound = .{};
var gameplaySfx: Sound = .{};
var gameoverSfx: Sound = .{};
var dieSfx: Sound = .{};
var sounds_loaded = false;

pub fn loadLevelSounds(engine: *game.engine.Engine) game.platform.PlatformError!void {
    if (sounds_loaded) return;
    sounds_loaded = true;
    introSfx = try engine.platform.loadSound("assets/sfx/intro.mp3");
    outroSfx = try engine.platform.loadSound("assets/sfx/outro.mp3");
    // gameplaySfx = try engine.platform.loadSound("assets/sfx/gameplay.mp3");
    gameoverSfx = try engine.platform.loadSound("assets/sfx/gameover.mp3");
    dieSfx = try engine.platform.loadSound("assets/sfx/death.mp3");
}

const LevelFile = struct {
    name: []const u8 = undefined,
    title: []const u8 = undefined,
    contents: []const u8 = undefined,
    levels: u16 = 0,
};

pub const level_files: [6]LevelFile = [_]LevelFile{
    .{
        .name = "original",
        .title = "Original",
        .contents = @embedFile("levels/original.txt"),
        .levels = 150,
    },
    .{
        .name = "championship",
        .title = "Championship",
        .contents = @embedFile("levels/championship.txt"),
        .levels = 50,
    },
    .{
        .name = "fanbook",
        .title = "Fanbook",
        .contents = @embedFile("levels/fanbook.txt"),
        .levels = 65,
    },
    .{
        .name = "professional",
        .title = "Professional",
        .contents = @embedFile("levels/professional.txt"),
        .levels = 149,
    },
    .{
        .name = "revenge",
        .title = "Revenge",
        .contents = @embedFile("levels/revenge.txt"),
        .levels = 16,
    },
    .{
        .name = "scenes",
        .title = "Scenes",
        .contents = @embedFile("levels/scenes.txt"),
        .levels = 2,
    },
};

pub fn loadLevelFile(name: []const u8) *const LevelFile {
    for (0..level_files.len) |idx| {
        const t = &level_files[idx];
        if (std.mem.indexOf(u8, t.name, name)) |_| {
            return t;
        }
    }
    unreachable;
}

pub fn loadLevelFileByIndex(index: usize) *const LevelFile {
    return &level_files[index];
}

pub const MapTile = struct {
    base: i16 = 0,
    act: i16 = 0,
    c: u8 = 0, // character
    b: u8 = 0, // base character
    a: ?*Anim = null,
};

var level_instance: *Level = undefined;

pub const Level = struct {
    allocator: Allocator,
    source: u16,
    level: u16,
    tiles: [LEVEL_COLUMNS][LEVEL_ROWS]MapTile = undefined,
    width: usize = 0,
    height: usize = 0,
    gold_count: usize = 0,
    base_gold_count: usize = 0,
    first_render: bool = true,

    pub fn init(allocator: Allocator, source: u16, level: u16) !*Level {
        const level_map = try allocator.create(Level);
        level_map.* = Level{
            .allocator = allocator,
            .source = source,
            .level = level,
            .gold_count = 0,
            .base_gold_count = 0,
            .width = LEVEL_COLUMNS,
            .height = LEVEL_ROWS,
            .first_render = true,
        };

        level_instance = level_map;
        return level_map.load();
    }

    pub fn initPreview(allocator: Allocator, source: u16, level: u16) !*Level {
        const level_map = try allocator.create(Level);
        level_map.* = Level{
            .allocator = allocator,
            .source = source,
            .level = level,
            .gold_count = 0,
            .base_gold_count = 0,
            .width = LEVEL_COLUMNS,
            .height = LEVEL_ROWS,
            .first_render = true,
        };

        return level_map.load();
    }

    pub fn loadScene(self: *Level, index: u16) !*Level {
        const ts = self.source;
        const tl = self.level;

        self.source = 5;
        self.level = index;
        _ = try self.load();

        self.source = ts;
        self.level = tl;
        return self;
    }

    pub fn load(self: *Level) !*Level {
        const level_file = loadLevelFileByIndex(self.source);

        // std.debug.print("loading {} {}\n", .{self.source, self.level});

        if (self.level >= level_file.levels) {
            self.level = 0;
        }
        const level_index: usize = self.level;

        var anims = anim.Animations.instance();
        anims.clear();

        var enemies = Enemies.instance();
        enemies.reset();

        var split_iter = std.mem.splitSequence(u8, level_file.contents, "~");
        var i: usize = 0;
        var found = false;

        while (split_iter.next()) |section| {
            if (i == level_index) {
                found = true;
                var line_iter = std.mem.splitScalar(u8, section, '\n');
                var row_idx: usize = 0;
                while (line_iter.next()) |line| {

                    // skip empty lines (common after split)
                    if (row_idx == 0 and line.len == 0) continue;
                    if (row_idx >= LEVEL_ROWS) break;

                    // std.debug.print("{} {s}\n", .{row_idx, line});

                    const row_str = line;
                    for (row_str, 0..) |c, col_idx| {
                        // reset
                        self.tiles[col_idx][row_idx] = MapTile{};

                        const cc: u8 = switch (c) {
                            ' ' => Tile.EMPTY,
                            '#' => Tile.BLOCK,
                            '@' => Tile.SOLID,
                            'H' => Tile.LADDR,
                            '-' => Tile.BAR,
                            'X' => Tile.TRAP,
                            'S' => Tile.HLADR,
                            '$' => blk: {
                                self.gold_count += 1;
                                break :blk Tile.GOLD;
                            },
                            '0' => blk: {
                                // GUARD_T,
                                var g = &enemies.guards[enemies.count];
                                g.reset(.{
                                    .x = @intCast(col_idx),
                                    .y = @intCast(row_idx),
                                });
                                enemies.count += 1;
                                break :blk Tile.EMPTY;
                            },
                            '&' => blk: {
                                // RUNNER_T
                                Runner.instance().reset(.{
                                    .x = @intCast(col_idx),
                                    .y = @intCast(row_idx),
                                });
                                break :blk Tile.EMPTY;
                            },
                            else => Tile.EMPTY, // default/fallback
                        };

                        self.tiles[col_idx][row_idx].c = c;
                        self.tiles[col_idx][row_idx].b = c;
                        self.tiles[col_idx][row_idx].base = cc;
                        self.tiles[col_idx][row_idx].act = cc;
                        // std.debug.print("{c}{} ", .{c, cc});

                    }

                    row_idx += 1;
                }
                break;
            }
            i += 1;
        }

        self.first_render = true;
        checkGold();
        self.base_gold_count = self.gold_count;
        return self;
    }

    pub fn setNext(self: *Level) !*Level {
        self.level += 1;
        return self;
    }

    pub fn deinit(self: *Level) void {
        self.allocator.destroy(self);
    }

    pub fn instance() *Level {
        return level_instance;
    }
};

fn showHiddenLaddr() void {
    const level = Level.instance();
    var map = &level.tiles;
    for (0..level.height) |y| {
        for (0..level.width) |x| {
            if (map[x][y].base == Tile.HLADR) {
                map[x][y].base = Tile.LADDR;
                map[x][y].c = 'H';
            }
        }
    }
}

pub fn checkGold() void {
    const level = Level.instance();
    const map = &level.tiles;
    var gold_count: usize = 0;
    for (0..level.height) |y| {
        for (0..level.width) |x| {
            if (map[x][y].base == Tile.GOLD) {
                gold_count += 1;
            }
        }
    }

    const enemies = Enemies.instance();
    for (0..enemies.count) |idx| {
        const g = &enemies.guards[idx];
        if (g.hasGold > 0) {
            gold_count += 1;
        }
    }

    level.gold_count = gold_count;
    if (level.gold_count <= 0) {
        showHiddenLaddr();
    }

    // std.debug.print("{}\n", .{gold_count});
}

pub fn playSoundIntro() void {
    game.engine.instance().sound.stop(outroSfx);
    game.engine.instance().sound.stop(gameplaySfx);
    game.engine.instance().sound.play(introSfx, false);
}

pub fn playSoundOutro() void {
    game.engine.instance().sound.play(outroSfx, false);
    game.engine.instance().sound.stop(introSfx);
    game.engine.instance().sound.stop(gameplaySfx);
}

pub fn playSoundGamePlay() void {
    // game.engine.instance().sound.stop(introSfx);
    // game.engine.instance().sound.play(gameplaySfx, true);
}

pub fn playSoundGameOver() void {
    game.engine.instance().sound.stop(gameplaySfx);
    game.engine.instance().sound.play(gameoverSfx, false);
}

pub fn playSoundDie() void {
    game.engine.instance().sound.stop(introSfx);
    game.engine.instance().sound.stop(gameplaySfx);
    game.engine.instance().sound.play(dieSfx, false);
}

pub fn stopLevelSounds() void {
    game.engine.instance().sound.stop(introSfx);
    game.engine.instance().sound.stop(gameplaySfx);
    game.engine.instance().sound.stop(dieSfx);
}
