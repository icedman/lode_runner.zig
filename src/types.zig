const std = @import("std");

pub const Pos = struct {
    x: u16 = 0,
    y: u16 = 0,
    xOffset: i16 = 0,
    yOffset: i16 = 0,
};

pub const Hole = struct {
    x: u16 = 0,
    y: u16 = 0,
    action: i16 = 0,
};

pub const Action = struct {
    pub const UNKNOWN = -1;
    pub const STOP = 0;
    pub const LEFT = 1;
    pub const RIGHT = 2;
    pub const UP = 3;
    pub const DOWN = 4;
    pub const FALL = 5;
    pub const FALL_BAR = 6;
    pub const DIG_LEFT = 7;
    pub const DIG_RIGHT = 8;
    pub const DIGGING = 9;
    pub const FILLING = 10;
    pub const IN_HOLE = 11;
    pub const CLIMB_OUT = 12;
    pub const REBORN = 13;
    pub const DEAD = 14;
};

pub const State = struct {
    pub const OK_TO_MOVE = 1;
    pub const FALLING = 2;
};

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
pub const Tile = struct {
    pub const EMPTY = 0x00;
    pub const BLOCK = 0x01;
    pub const SOLID = 0x02;
    pub const LADDR = 0x03;
    pub const BAR = 0x04;
    pub const TRAP = 0x05;
    pub const HLADR = 0x06;
    pub const GOLD = 0x07;
    pub const GUARD = 0x08;
    pub const RUNNER = 0x09;
    pub const TRAP_REVEALED = 0x10;
};

pub const NO_OF_TILES_X = 28;
pub const NO_OF_TILES_Y = 16;
pub const maxTileX = NO_OF_TILES_X - 1;
pub const maxTileY = NO_OF_TILES_Y - 1;

pub const scaleDown = 1;
pub const tileWidth = 16; // 40 / scaleDown;
pub const tileHeight = 16; // 44 / scaleDown;
pub const W2 = tileWidth / 2;
pub const W4 = tileWidth / 4;
pub const H2 = tileWidth / 2;
pub const H4 = tileWidth / 4;

pub const xMove = 2 / scaleDown;
pub const yMove = 2 / scaleDown;

var r: std.Random.DefaultPrng = std.Random.DefaultPrng.init(0);
var rand: std.Random = r.random();

/// Seed the random number generator to a particular state
pub fn randSeed(seed: u64) void {
    r = std.Random.DefaultPrng.init(seed);
    rand = r.random();
}

/// A random `u64`
pub fn randU64() u64 {
    return rand.int(u64);
}

/// A random float between min and max
pub fn randFloat(min: f32, max: f32) f32 {
    return min + rand.float(f32) * (max - min);
}

/// A random int between min and max (inclusive)
pub fn randInt(min: i32, max: i32) i32 {
    return rand.intRangeAtMost(i32, min, max);
}
