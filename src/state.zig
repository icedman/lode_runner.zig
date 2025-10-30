const std = @import("std");
const lvl = @import("level.zig");

var state_instance: GameState = .{};

pub const GameState = struct {
    pub const WAIT = 0x10;
    pub const WAIT_NEXT = 0x11;
    pub const START_GAME = 0x21;
    pub const START_LEVEL = 0x22;
    pub const PAUSE = 0x30;
    pub const PLAYING = 0x40;
    pub const PLAYING_DIED = 0x41;
    pub const GAME_WIN = 0x50;
    pub const GAME_OVER = 0x51;

    state: u8 = 0,
    level: u16 = 0,
    lives: u8 = 0,
    pack: u8 = 0,

    pub fn instance() *GameState {
        return &state_instance;
    }

    pub fn newGame(self: *GameState) void {
        self.lives = 3;
        self.state = GameState.START_GAME;
    }

    pub fn gameWin(self: *GameState) void {
        self.state = GameState.GAME_WIN;
    }

    pub fn gameOver(self: *GameState) void {
        self.state = GameState.GAME_OVER;
    }
};
