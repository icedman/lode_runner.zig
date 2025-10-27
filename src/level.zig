const std = @import("std");
const runner = @import("runner.zig");
const guard = @import("guard.zig");
const types = @import("types.zig");
const anim = @import("anim.zig");
const Allocator = std.mem.Allocator;

const Runner = runner.Runner;
const Enemies = guard.Enemies;
const Anim = anim.Anim;
const Tile = types.Tile;

pub const LEVEL_COLUMNS = types.NO_OF_TILES_X;
pub const LEVEL_ROWS = types.NO_OF_TILES_Y;

const LevelFile = struct {
    name: []const u8 = undefined,
    contents: []const u8 = undefined,
};

pub const level_files: [1]LevelFile = [_]LevelFile{
    .{
        .name = "original",
        .contents = @embedFile("levels/original.txt"),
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

pub const MapTile = struct {
    base: i16 = 0,
    act: i16 = 0,
    c: u8 = 0,
    b: u8 = 0,
    a: ?*Anim = null,
};

var level_instance: *Level = undefined;

pub const Level = struct {
    allocator: Allocator,
    level: usize,
    source: []const u8,
    tiles: [LEVEL_COLUMNS][LEVEL_ROWS]MapTile = undefined,
    width: usize = 0,
    height: usize = 0,
    gold_count: usize = 0,
    first_render: bool = true,

    pub fn init(allocator: Allocator, source: []const u8, level: usize) !*Level {
        const level_map = try allocator.create(Level);
        level_map.* = Level{
            .allocator = allocator,
            .source = source,
            .level = level,
            .gold_count = 0,
            .width = LEVEL_COLUMNS,
            .height = LEVEL_ROWS,
            .first_render = true,
        };

        level_instance = level_map;
        return level_map.load();
    }

    pub fn load(self: *Level) !*Level {
        const level_file = loadLevelFile("original");
        const level_index: usize = 0; // choose which level to show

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
                    // if (line.len > 0)
                    //     std.debug.print("{s}\n", .{line});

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

        // if (!found) {
        //     std.debug.print("Level {} not found.\n", .{level_index});
        // }

        return self;
    }

    pub fn loadJSON(self: *Level) !*Level {
        const data = loadLevelFile("original");
        const parsed = try std.json.parseFromSlice(std.json.Value, self.allocator, data.contents, .{ .ignore_unknown_fields = true });
        defer parsed.deinit();
        const root = parsed.value;

        const level = self.level;

        var anims = anim.Animations.instance();
        anims.clear();

        var enemies = Enemies.instance();
        enemies.reset();

        if (root == .object) {
            var it = root.object.iterator();
            while (it.next()) |kv| {
                const k = kv.key_ptr.*;
                const ki = try std.fmt.parseInt(u16, k, 10);
                if (ki == level) {
                    const v = kv.value_ptr.*;
                    if (v == .array) {
                        for (v.array.items, 0..) |row, row_idx| {
                            if (row == .string) {
                                const row_str = row.string;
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
                            }
                        }
                    }
                    break;
                }
            }
        }

        return self;
    }

    pub fn loadNext(self: *Level) !*Level {
        self.level += 1;
        return self.load();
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
