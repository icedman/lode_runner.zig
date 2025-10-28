const std = @import("std");

var state_instance: GameState = .{};

pub const GameState = struct {
    const WAIT = 0x0;
    const START_GAME = 0x11;
    const START_LEVEL = 0x12;
    const PAUSE = 0x20;
    const PLAYING = 0x30;
    const GAME_WIN = 0x40;
    const GAME_OVER = 0x41;

    state: u8 = 0,
    level: u8 = 0,
    lives: u8 = 0,

    pub fn instance() *GameState {
        return &state_instance;
    }

    pub fn newGame(self: *GameState) void {
        self.lives = 3;
        self.state = GameState.LOAD;
    }

    pub fn gameWin(self: *GameState) void {
        self.state = GameState.GAME_WIN;
    }

    pub fn gameOver(self: *GameState) void {
        self.state = GameState.GAME_OVER;
    }
};

