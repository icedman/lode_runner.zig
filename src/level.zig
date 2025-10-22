const std = @import("std");
const runner = @import("runner.zig");
const types = @import("types.zig");
const Allocator = std.mem.Allocator;

const Runner = runner.Runner;
const Tile = types.Tile;

pub const LEVEL_COLUMNS = types.NO_OF_TILES_X;
pub const LEVEL_ROWS = types.NO_OF_TILES_Y;

pub const MapTile = struct {
    base: i16,
    act: i16,
    c: u8,
};

var level_instance: *Level = undefined;

pub const Level = struct {
    allocator: Allocator,
    level: usize,
    source: []const u8,
    tiles: [LEVEL_COLUMNS][LEVEL_ROWS]MapTile = undefined,
    width: usize = 0,
    height: usize = 0,

    pub fn init(allocator: Allocator, source: []const u8, level: usize) !*Level {
        const data = @embedFile("./levels/original.json");
        const parsed = try std.json.parseFromSlice(std.json.Value, allocator, data, .{ .ignore_unknown_fields = true });
        defer parsed.deinit();
        const root = parsed.value;

        const level_map = try allocator.create(Level);
        level_map.* = Level{
            .allocator = allocator,
            .source = source,
            .level = level,
            .width = LEVEL_COLUMNS,
            .height = LEVEL_ROWS,
        };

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
                                    level_map.tiles[col_idx][row_idx].act = Tile.EMPTY;
                                    const cc: u8 = switch (c) {
                                        ' ' => Tile.EMPTY,
                                        '#' => Tile.BLOCK,
                                        '@' => Tile.SOLID,
                                        'H' => Tile.LADDR,
                                        '-' => Tile.BAR,
                                        'X' => Tile.TRAP,
                                        'S' => Tile.HLADR,
                                        '$' => Tile.GOLD,
                                        '0' => blk: {
                                            // GUARD_T,
                                            level_map.tiles[col_idx][row_idx].act = Tile.GUARD;
                                            break :blk Tile.EMPTY;
                                        },
                                        '&' => blk: {
                                            // RUNNER_T
                                            Runner.instance().pos = .{
                                                .x = @intCast(col_idx),
                                                .y = @intCast(row_idx),
                                            };
                                            level_map.tiles[col_idx][row_idx].act = Tile.RUNNER;
                                            break :blk Tile.EMPTY;
                                        },
                                        else => Tile.EMPTY, // default/fallback
                                    };

                                    level_map.tiles[col_idx][row_idx].c = c;
                                    level_map.tiles[col_idx][row_idx].base = cc;
                                    // std.debug.print("{c}{} ", .{c, cc});
                                }
                                std.debug.print("\n", .{});
                            }
                        }
                    }
                    break;
                }
            }
        }

        level_instance = level_map;
        return level_map;
    }

    pub fn deinit(self: *Level) void {
        self.allocator.destroy(self);
    }

    pub fn instance() *Level {
        return level_instance;
    }
};
