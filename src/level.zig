const std = @import("std");
const Allocator = std.mem.Allocator;

const LEVEL_ROWS = 16;
const LEVEL_COLUMNS = 16;

// value | Character | Type
// ------+-----------+-----------
//  0x0  |  <space>  | Empty space
//  0x1  |     #     | Normal Brick
//  0x2  |     @     | Solid Brick
//  0x3  |     H     | Ladder
//  0x4  |     -     | Hand-to-hand bar (Line of rope)
//  0x5  |     X     | False brick
//  0x6  |     S     | Ladder appears at end of level
//  0x7  |     $     | Gold chest
//  0x8  |     0     | Guard
//  0x9  |     &     | Player

const EMPTY_T  = 0x00; 
const BLOCK_T  = 0x01; 
const SOLID_T  = 0x02; 
const LADDR_T  = 0x03; 
const BAR_T    = 0x04; 
const TRAP_T   = 0x05; 
const HLADR_T  = 0x06; 
const GOLD_T   = 0x07;
const GUARD_T  = 0x08;
const RUNNER_T = 0x09;

pub const MapTile = struct {
    id: usize,
};

pub const Level = struct {
    allocator: Allocator,
    level: usize,
    source: []const u8,
    tiles: [LEVEL_ROWS][LEVEL_COLUMNS]MapTile = undefined,

    pub fn init(allocator: Allocator, source: []const u8, level: usize) !Level {
        const data = @embedFile("./levels/original.json");
        const parsed = try std.json.parseFromSlice(std.json.Value, allocator, data, .{ .ignore_unknown_fields = true });
        defer parsed.deinit();
        const root = parsed.value;

        if (root == .object) {
            var it = root.object.iterator();
            while (it.next()) |kv| {
                const k = kv.key_ptr.*;
                const ki = try std.fmt.parseInt(u16, k, 10);

                if (ki == level) {
                    const v = kv.value_ptr.*;
                    if (v == .array) {
                        for(v.array.items) |row| {
                            if (row == .string) {
                                const row_str = row.string;
                                for(row_str) |c| {
                                    std.debug.print("{c}", .{c});
                                }
                                std.debug.print("\n", .{});
                                // std.debug.print("{s}\n", .{row_str});
                            }
                        }
                    }
                    break;
                }
            }
        }

        return Level {
            .allocator = allocator,
            .source = source,
            .level = level,
        };
    }
};
