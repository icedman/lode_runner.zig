const std = @import("std");
const types = @import("types.zig");
const level = @import("level.zig");
const anim = @import("anim.zig");
const grd = @import("guard.zig");
const state = @import("state.zig");
const Allocator = std.mem.Allocator;

const game = @import("game");
const Sound = game.sound.Sound;

const Pos = types.Pos;
const Action = types.Action;
const State = types.State;
const Tile = types.Tile;
const GameState = state.GameState;
const Level = level.Level;
const Hole = types.Hole;
const Anim = anim.Anim;
const Enemies = grd.Enemies;

const maxTileX = types.maxTileX;
const maxTileY = types.maxTileY;
const yMove = types.yMove;
const xMove = types.xMove;
const tileW = types.tileWidth;
const tileH = types.tileHeight;
const H2 = types.H2;
const W2 = types.W2;
const H4 = types.H4;
const W4 = types.W4;

var runner_instance: *Runner = undefined;
var holes: [16]Hole = [_]Hole{Hole{}} ** 16;
var hole_idx: usize = 0;

const DIG_FRAMES = 8;
const FILL_FRAMES = 100;
const DIE_FRAMES = 24;

const DIG_SEQUENCE = [_]u8{ 11, 22, 33, 44, 55 };
const FILL_SEQUENCE = [_]u8{
    18, 18, 18, 18, 18,
    18, 18, 18, 18, 18,
    18, 18, 18, 18, 18,
    18, 18, 18, 18, 18,
    18, 18, 18, 18, 18,
    18, 18, 18, 18, 18,
    56, 45, 34, 23, 12,
};

const checkGold = level.checkGold;
const removeGold = grd.removeGold;

// todo these get run despite not yet being used
var idleAnim: ?*Anim = null;
var walkAnim: ?*Anim = null;
var climbAnim: ?*Anim = null;
var hangAnim: ?*Anim = null;
var fallAnim: ?*Anim = null;
var digAnim: ?*Anim = null;
var dieAnim: ?*Anim = null;
var waveAnim: ?*Anim = null;

var fallSfx: Sound = .{};
var digSfx: Sound = .{};
var stepSfx: Sound = .{};
var ladderSfx: Sound = .{};
var goldSfx: Sound = .{};
var everyGoldSfx: Sound = .{};
var sounds_loaded = false;

pub fn loadRunnerSounds(engine: *game.engine.Engine) game.platform.PlatformError!void {
    if (sounds_loaded) return;
    sounds_loaded = true;
    fallSfx = try engine.platform.loadSound("assets/sfx/fall.mp3");
    digSfx = try engine.platform.loadSound("assets/sfx/dig.mp3");
    stepSfx = try engine.platform.loadSound("assets/sfx/step1.mp3");
    ladderSfx = try engine.platform.loadSound("assets/sfx/ladder1.mp3");
    goldSfx = try engine.platform.loadSound("assets/sfx/gold.mp3");
    everyGoldSfx = try engine.platform.loadSound("assets/sfx/everygold.mp3");
}

pub const Runner = struct {
    allocator: Allocator,
    pos: Pos = .{},
    state: u8 = State.OK_TO_MOVE,
    action: i16 = Action.UNKNOWN,
    animation: i16 = Action.UNKNOWN,
    lastLeftRight: i16 = Action.UNKNOWN,
    facing: i16 = Action.LEFT,
    anim: ?*Anim = null,
    sound: Sound = .{},
    in_ladder: bool = false,
    in_hladder: bool = false,

    pub fn init(allocator: Allocator) !*Runner {
        const runner = try allocator.create(Runner);
        runner_instance = runner;
        runner.* = .{
            .allocator = allocator,
        };
        return runner;
    }

    pub fn deinit(self: *Runner) void {
        self.allocator.destroy(self);
    }

    pub fn reset(self: *Runner, pos: Pos) void {
        self.pos = pos;
        self.state = State.OK_TO_MOVE;
        self.action = Action.UNKNOWN;
        self.lastLeftRight = Action.UNKNOWN;
        for (0..holes.len) |idx| {
            holes[idx].action = Action.STOP;
        }

        // clear this somewhere
        var anims = anim.Animations.instance();

        idleAnim = anims.addAnimation(1, null);
        if (idleAnim) |a| {
            a.loop = true;
            a.setSequence(([_]u8{1})[0..]);
        }
        walkAnim = anims.addAnimation(4, null);
        if (walkAnim) |a| {
            a.loop = true;
            a.setSequence(([_]u8{ 0, 1, 2, 3 })[0..]);
        }
        climbAnim = anims.addAnimation(4, null);
        if (climbAnim) |a| {
            a.loop = true;
            a.setSequence(([_]u8{ 12, 13, 14, 15 })[0..]);
        }
        hangAnim = anims.addAnimation(4, null);
        if (hangAnim) |a| {
            a.loop = true;
            a.setSequence(([_]u8{ 16, 17, 18, 19 })[0..]);
        }
        fallAnim = anims.addAnimation(4, null);
        if (fallAnim) |a| {
            a.loop = true;
            a.setSequence(([_]u8{ 4, 5, 6, 7 })[0..]);
        }
        waveAnim = anims.addAnimation(8, null);
        if (waveAnim) |a| {
            a.loop = true;
            a.setSequence(([_]u8{ 20, 21, 22, 23 })[0..]);
        }
        digAnim = anims.addAnimation(4, null);
        if (digAnim) |a| {
            a.loop = true;
            a.setSequence(([_]u8{ 24, 24, 25, 26, 26 })[0..]);
        }
        dieAnim = anims.addAnimation(12, null);
        if (dieAnim) |a| {
            a.loop = true;
            a.setSequence(([_]u8{ 28, 29, 30, 31, 32, 33, 34, 35, 10, 10, 10, Anim.STOP })[0..]);
        }
        self.anim = idleAnim;
    }

    pub fn instance() *Runner {
        return runner_instance;
    }
};

// ---------------------------------------------------------------------------
// moveRunner
// ---------------------------------------------------------------------------
pub fn moveRunner(keyAction: i16) void {
    if (isDigging()) {
        return;
    }
    const runner = Runner.instance();
    const x: u16 = runner.pos.x;
    const xOffset: i16 = runner.pos.xOffset;
    const y: u16 = runner.pos.y;
    const yOffset: i16 = runner.pos.yOffset;

    if (runner.action == Action.DEAD) {
        return;
    }

    // std.debug.print("{}\n", .{keyAction});

    const map = &Level.instance().tiles;
    var curState: i16 = 0;
    const curToken: i16 = map[x][y].base;
    var nextToken: i16 = 0;

    // std.debug.print("{}\n", .{curToken});

    runner.in_ladder = (curToken == Tile.LADDR);
    runner.in_hladder = map[x][y].c == 'H';

    // Ladder or bar (and on bar only when yOffset == 0)
    if (curToken == Tile.LADDR or (curToken == Tile.BAR and yOffset == 0)) {
        curState = 1; // STATE_OK_TO_MOVE -> replace with your constant if available
    } else if (yOffset < 0) {
        curState = 2; // STATE_FALLING
    } else if (y < maxTileY) {
        nextToken = map[x][y + 1].act;
        if (nextToken == Tile.EMPTY) {
            curState = 2; // falling
        } else if (nextToken == Tile.BLOCK or nextToken == Tile.LADDR or nextToken == Tile.SOLID) {
            curState = 1; // ok to move
        } else if (nextToken == Tile.GUARD) {
            curState = 1;
        } else {
            curState = 2;
        }
    } else {
        // y == maxTileY
        curState = 1;
    }

    if (curState == 2) { // FALLING
        // recompute nextToken for checks
        nextToken = if (y < maxTileY) map[x][y + 1].act else Tile.BLOCK;
        const stayCurrPos: bool = (y >= maxTileY) or
            (nextToken == Tile.BLOCK) or (nextToken == Tile.SOLID) or (nextToken == Tile.GUARD);
        runnerMoveStep(Action.FALL, stayCurrPos);
        return;
    }

    // ----- Check Key Action -----
    var moveStep: i16 = Action.STOP;
    var stayCurrPos: bool = true;
    switch (keyAction) {
        Action.UP => {
            nextToken = if (y > 0) map[x][y - 1].act else Tile.BLOCK;
            stayCurrPos = (y <= 0 or nextToken == Tile.BLOCK or nextToken == Tile.SOLID or nextToken == Tile.TRAP);
            if (y > 0 and map[x][y].base != Tile.LADDR and yOffset < types.H4 and yOffset > 0 and map[x][y + 1].base == Tile.LADDR) {
                stayCurrPos = true;
                moveStep = Action.UP;
            } else if (!(map[x][y].base != Tile.LADDR and (yOffset <= 0 or map[x][y + 1].base != Tile.LADDR) or
                (yOffset <= 0 and stayCurrPos)))
            {
                moveStep = Action.UP;
            }
        },
        Action.DOWN => {
            stayCurrPos = (y >= maxTileY) or ((map[x][y + 1].act) == Tile.BLOCK) or (map[x][y + 1].act == Tile.SOLID);
            if (!(yOffset >= 0 and stayCurrPos)) moveStep = Action.DOWN;
        },
        Action.LEFT => {
            stayCurrPos = (x <= 0) or (map[x - 1][y].act == Tile.BLOCK) or (map[x - 1][y].act == Tile.SOLID) or (map[x - 1][y].act == Tile.TRAP);
            if (!(xOffset <= 0 and stayCurrPos)) moveStep = Action.LEFT;
        },
        Action.RIGHT => {
            stayCurrPos = (x >= maxTileX) or (map[x + 1][y].act == Tile.BLOCK) or (map[x + 1][y].act == Tile.SOLID) or (map[x + 1][y].act == Tile.TRAP);
            if (!(xOffset >= 0 and stayCurrPos)) moveStep = Action.RIGHT;
        },
        Action.DIG_LEFT, Action.DIG_RIGHT => {
            if (ok2Dig(keyAction)) {
                runnerMoveStep(keyAction, stayCurrPos);
                digHole(keyAction);
            } else {
                runnerMoveStep(Action.STOP, stayCurrPos);
            }
            // keyAction = Action.STOP;
            return;
        },
        else => {},
    }

    runnerMoveStep(moveStep, stayCurrPos);
}

// var snd_skip: usize = 0;

// ---------------------------------------------------------------------------
// runnerMoveStep
// ---------------------------------------------------------------------------
pub fn runnerMoveStep(action: i16, stayCurrPos: bool) void {
    // std.debug.print("{} {}\n", .{action, stayCurrPos});
    const runner = Runner.instance();
    var x: u16 = runner.pos.x;
    var xOffset: i16 = runner.pos.xOffset;
    var y: u16 = runner.pos.y;
    var yOffset: i16 = runner.pos.yOffset;

    const map = &Level.instance().tiles;

    var curToken: i16 = 0;
    // var nextToken: i16 = 0;
    var centerX: i16 = Action.STOP;
    var centerY: i16 = Action.STOP;
    // const curShape: []const u8 = "";//runner.shape;
    // var newShape: []const u8 = ""; //runner.shape;

    // interpret action for center movement
    switch (action) {
        Action.DIG_LEFT, Action.DIG_RIGHT => {
            xOffset = 0;
            yOffset = 0;
        },
        Action.UP, Action.DOWN, Action.FALL => {
            if (xOffset > 0) {
                centerX = Action.LEFT;
            } else if (xOffset < 0) {
                centerX = Action.RIGHT;
            }
        },
        Action.LEFT, Action.RIGHT => {
            if (yOffset > 0) {
                centerY = Action.UP;
            } else if (yOffset < 0) {
                centerY = Action.DOWN;
            }
        },
        else => {},
    }

    curToken = map[x][y].base;
    if (curToken == Tile.TRAP) {
        // reveal trap
        map[x][y].c = ' ';
    }

    // UP
    if (action == Action.UP) {
        yOffset -= yMove;
        if (stayCurrPos and yOffset < 0) {
            yOffset = 0;
        } else if (yOffset < -H2) {
            if (curToken == Tile.BLOCK or curToken == Tile.HLADR) curToken = Tile.EMPTY;
            map[x][y].act = curToken;
            y -= 1;
            yOffset = tileH + yOffset;
            // if (map[x][y].act == Tile.GUARD and guardAlive(x, y)) setRunnerDead();
        }
        // newShape = "runUpDn";
    }

    if (centerY == Action.UP) {
        yOffset -= yMove;
        if (yOffset < 0) yOffset = 0;
    }

    // DOWN / FALL
    if (action == Action.DOWN or action == Action.FALL) {
        var holdOnBar: bool = false;
        if (curToken == Tile.BAR) {
            if (yOffset < 0) {
                holdOnBar = true;
            } else if (action == Action.DOWN and y < maxTileY and map[x][y + 1].act != Tile.LADDR) {
                // force to fall
                // leave `action` as Action.FALL for shape handling below
                // shadowing `action` not allowed; we'll use a local flag
            }
        }

        yOffset += yMove;

        if (holdOnBar and yOffset >= 0) {
            yOffset = 0;
            // fall-bar state
            // we'll set shape below
        }
        if (stayCurrPos and yOffset > 0) {
            yOffset = 0;
        } else if (yOffset > H2) {
            if (curToken == Tile.BLOCK or curToken == Tile.HLADR) curToken = Tile.EMPTY;
            map[x][y].act = curToken;
            y += 1;
            yOffset = yOffset - tileH;
            // if (map[x][y].act == Tile.GUARD and guardAlive(x, y)) setRunnerDead();
        }

        if (action == Action.DOWN) {
            // newShape = "runUpDn";
        } else {
            // Action.FALL or Action.FALL_BAR
            if (y < maxTileY and map[x][y + 1].act == Tile.GUARD) {
                // const id = getGuardId(x, y + 1);
                // clamp yOffset to guard pos if needed (assumes guard has pos.yOffset)
                // const guardYOffset = getGuardPosYOffset(id);
                // if (yOffset > guardYOffset) yOffset = guardYOffset;
            }

            // if (action == Action.FALL_BAR) {
            //     if (runner.lastLeftRight == Action.LEFT) {
            //         newShape = "barLeft";
            //     } else {
            //         newShape = "barRight";
            //     }
            // } else {
            //     if (runner.lastLeftRight == Action.LEFT) {
            //         newShape = "fallLeft";
            //     } else {
            //         newShape = "fallRight";
            //     }
            // }
        }
    }

    if (centerY == Action.DOWN) {
        yOffset += yMove;
        if (yOffset > 0) yOffset = 0;
    }

    // LEFT
    if (action == Action.LEFT) {
        xOffset -= xMove;
        if (stayCurrPos and xOffset < 0) {
            xOffset = 0;
        } else if (xOffset < -W2) {
            if (curToken == Tile.BLOCK or curToken == Tile.HLADR) curToken = Tile.EMPTY;
            map[x][y].act = curToken;
            x -= 1;
            xOffset = tileW + xOffset;
            // if (map[x][y].act == Tile.GUARD and guardAlive(x, y)) setRunnerDead();
        }
        // if (curToken == Tile.BAR) {
        //     newShape = "barLeft";
        // } else {
        //     newShape = "runLeft";
        // }
    }

    if (centerX == Action.LEFT) {
        xOffset -= xMove;
        if (xOffset < 0) xOffset = 0;
    }

    // RIGHT
    if (action == Action.RIGHT) {
        xOffset += xMove;
        if (stayCurrPos and xOffset > 0) {
            xOffset = 0;
        } else if (xOffset > W2) {
            if (curToken == Tile.BLOCK or curToken == Tile.HLADR) curToken = Tile.EMPTY;
            map[x][y].act = curToken;
            x += 1;
            xOffset = xOffset - tileW;
            // if (map[x][y].act == Tile.GUARD and guardAlive(x, y)) setRunnerDead();
        }
        // if (curToken == Tile.BAR) newShape = "barRight"; else newShape = "runRight";
    }

    if (centerX == Action.RIGHT) {
        xOffset += xMove;
        if (xOffset > 0) xOffset = 0;
    }

    // STOP vs movement finalization
    if (action == Action.STOP) {
        if (runner.action == Action.FALL) {
            game.engine.instance().sound.stop(fallSfx);
            // engine.sound.play("down");
        }
        if (runner.action != Action.STOP) {
            // runner.sprite.stop();
            runner.action = Action.STOP;
        }
    } else {
        // update sprite positions - ensure arithmetic types match your definitions
        // runner.sprite.x = (x * tileW + xOffset) * tileScale;
        // runner.sprite.y = (y * tileH + yOffset) * tileScale;
        runner.pos = Pos{ .x = @intCast(x), .y = @intCast(y), .xOffset = xOffset, .yOffset = yOffset };
        // if (curShape != newShape) {
        // runner.sprite.gotoAndPlay(newShape);
        // runner.shape = newShape;
        // }
        if (action != runner.action) {
            if (runner.action == Action.FALL) {
                game.engine.instance().sound.stop(fallSfx);
                //     engine.sound.stop(fallSfx);
                //     engine.sound.play("down");
                // } else if (action == Action.FALL) {
                //     engine.sound.play(fallSfx);
            }
            // runner.sprite.play();
        }
        if (action == Action.LEFT or action == Action.RIGHT) runner.lastLeftRight = action;
        runner.action = action;
    }

    map[x][y].act = Tile.RUNNER;

    // Check runner to get gold (MAX MOVE MUST < H4 & W4)
    if (map[x][y].base == Tile.GOLD and
        ((!(xOffset != 0) and yOffset >= 0 and yOffset < H4) or
            ((!(yOffset != 0) and xOffset >= 0 and xOffset < W4)) or
            (y < maxTileY and map[x][y + 1].base == Tile.LADDR and yOffset < H4)))
    {
        removeGold(x, y);
        game.engine.instance().sound.play(goldSfx, false);
        // engine.sound.play("getGold");
        checkGold();

        if (Level.instance().gold_count == 0) {
            game.engine.instance().sound.play(everyGoldSfx, false);
        }
        // if (playMode == PLAY_CLASSIC or playMode == PLAY_AUTO or playMode == PLAY_DEMO) {
        //     drawScore(SCORE_GET_GOLD);
        // } else {
        //     drawGold(1);
        // }
    }

    // check collision with guard
    checkCollision(x, y);

    // update sound
    const engine = game.engine.instance();
    const nextSound: Sound = switch (runner.action) {
        Action.RIGHT, Action.LEFT => blk: {
            if (curToken == Tile.BAR) {
                break :blk stepSfx;
            }
            break :blk stepSfx;
        },
        Action.DIG_RIGHT, Action.DIG_LEFT => digSfx,
        Action.UP, Action.DOWN => ladderSfx,
        Action.FALL, Action.FALL_BAR => fallSfx,
        else => Sound{},
    };

    // if (nextSound.id != runner.sound.id) {
    //     engine.sound.stop(runner.sound);

    // switch(runner.action) {
    //     Action.RIGHT, Action.LEFT, Action.UP, Action.DOWN => {},
    //     else => {
    //         snd_skip = 8;
    //     }
    // }
    //
    // if (snd_skip == 8) {
    //     engine.sound.play(nextSound, false);
    //     snd_skip = 0;
    // }
    // snd_skip += 1;

    engine.sound.play(nextSound, false);

    // runner.sound = nextSound;
    // }

    // update animation
    const nextAnim: ?*Anim = switch (runner.action) {
        Action.RIGHT, Action.LEFT => blk: {
            if (curToken == Tile.BAR) {
                break :blk hangAnim;
            }
            break :blk walkAnim;
        },
        Action.DIG_RIGHT, Action.DIG_LEFT => digAnim,
        Action.UP, Action.DOWN => climbAnim,
        Action.FALL, Action.FALL_BAR => fallAnim,
        Action.DEAD => dieAnim,
        else => blk: {
            if (curToken == Tile.BAR) {
                hangAnim.?.ticks = 0;
                break :blk hangAnim;
            }
            if (curToken == Tile.LADDR) {
                climbAnim.?.ticks = 0;
                break :blk climbAnim;
            }
            break :blk idleAnim;
        },
    };

    if (runner.anim != nextAnim) {
        runner.anim = nextAnim;
    }

    runner.facing = switch (runner.action) {
        Action.LEFT, Action.DIG_LEFT => Action.LEFT,
        Action.RIGHT, Action.DIG_RIGHT => Action.RIGHT,
        else => runner.facing,
    };
}

fn checkCollision(x: u16, y: u16) void {
    _ = x;
    _ = y;
    const runner = Runner.instance();
    const enemies = Enemies.instance();

    const rx: i16 = @as(i16, @intCast(runner.pos.x * types.tileWidth)) + runner.pos.xOffset;
    const ry: i16 = @as(i16, @intCast(runner.pos.y * types.tileHeight)) + runner.pos.yOffset;
    const tw6 = W2; // + W4; // replace with sprite widths?
    const th6 = H2; // + H4; // and heights?
    const twq: i32 = @as(i32, @intCast(tw6 * tw6));
    const thq: i32 = @as(i32, @intCast(th6 * tw6));
    for (0..enemies.count) |idx| {
        const g = &enemies.guards[idx];
        const gx: i16 = @as(i16, @intCast(g.pos.x * types.tileWidth)) + g.pos.xOffset;
        const gy: i16 = @as(i16, @intCast(g.pos.y * types.tileHeight)) + g.pos.yOffset;
        const dx: i32 = @as(i32, @intCast(rx - gx));
        const dy: i32 = @as(i32, @intCast(ry - gy));
        if ((dx * dx) < twq and (dy * dy) < thq) {
            setRunnerDead();
            break;
        }
    }
}

//Page 276 misc.c (book)
fn ok2Dig(nextMove: i16) bool {
    const runner = Runner.instance();
    const x: usize = @intCast(runner.pos.x);
    const y: usize = @intCast(runner.pos.y);

    const map = &Level.instance().tiles;
    var rc: bool = false;

    if (nextMove == Action.DIG_LEFT) {
        // debug("[x-1][y+1] = " + map[x-1][y+1].act + " [x-1][y] = " + map[x-1][y].act +
        // "[x-1][y].base = " + map[x-1][y].base );

        if (y < maxTileY and x > 0 and map[x - 1][y + 1].act == Tile.BLOCK and
            map[x - 1][y].act == Tile.EMPTY and map[x - 1][y].base != Tile.GOLD)
        {
            rc = true;
        }
    }
    if (nextMove == Action.DIG_RIGHT) {
        // debug("[x+1][y+1] = " + map[x+1][y+1].act + " [x+1][y] = " + map[x+1][y].act +
        // "[x+1][y].base = " + map[x+1][y].base );

        if (y < maxTileY and x < maxTileX and map[x + 1][y + 1].act == Tile.BLOCK and
            map[x + 1][y].act == Tile.EMPTY and map[x + 1][y].base != Tile.GOLD)
        {
            rc = true;
        }
    }

    return rc;
}

fn digHoleComplete(self: *Anim) void {
    if (self.data) |data| {
        const h: *Hole = @ptrCast(@alignCast(data));
        var map = &Level.instance().tiles;
        map[h.x][h.y].c = '_';
        map[h.x][h.y].a = null;
        map[h.x][h.y].act = Tile.EMPTY;
        fillHole(h);
    }
}

fn digHole(action: i16) void {
    const runner = Runner.instance();
    var x: u16 = runner.pos.x;
    var y: u16 = runner.pos.y;

    var map = &Level.instance().tiles;

    if (action == Action.DIG_LEFT) {
        x = runner.pos.x - 1;
        y = runner.pos.y;
    } else { //DIG RIGHT
        x = runner.pos.x + 1;
        y = runner.pos.y;
    }

    // map[x][y+1].bitmap.set({alpha:0}); //hide block (replace with digging image)
    var hole = &holes[hole_idx];
    hole_idx = @mod(hole_idx + 1, 16);

    var anims = anim.Animations.instance();
    const drillAnim = anims.addAnimation(DIG_FRAMES, digHoleComplete);
    hole.x = x;
    hole.y = y + 1;
    hole.action = Action.DIGGING;
    if (drillAnim) |an| {
        an.setData(hole);
        an.setSequence(DIG_SEQUENCE[0..]);
        map[x][y + 1].a = drillAnim;
        map[x][y + 1].c = ':';
    }
}

fn fillHoleComplete(self: *Anim) void {
    if (self.data) |data| {
        const h: *Hole = @ptrCast(@alignCast(data));
        h.action = Action.UNKNOWN;
        var map = &Level.instance().tiles;
        const trapped = map[h.x][h.y].act;
        map[h.x][h.y].c = map[h.x][h.y].b;
        map[h.x][h.y].a = null;
        map[h.x][h.y].act = map[h.x][h.y].base;

        if (trapped == Tile.GUARD) {
            grd.guardReborn(h.x, h.y);
            // const guard = grd.getGuardAt(h.x, h.y);
        }
        if (trapped == Tile.RUNNER) {
            setRunnerDead();
            // const runner = Runner.instance();
        }
    }
}

fn fillHole(hole: *Hole) void {
    var anims = anim.Animations.instance();
    const fillAnim = anims.addAnimation(FILL_FRAMES, fillHoleComplete);
    if (fillAnim) |an| {
        hole.action = Action.FILLING;
        an.setData(hole);
        an.setSequence(FILL_SEQUENCE[0..]);
        var map = &Level.instance().tiles;
        map[hole.x][hole.y].c = '_';
        map[hole.x][hole.y].a = fillAnim;
    }
}

fn isDigging() bool {
    for (holes) |h| {
        if (h.action == Action.DIGGING) return true;
    }
    return false;
}

pub fn getHoleAt(x: u16, y: u16) ?*Hole {
    for (0..holes.len) |idx| {
        const h = &holes[idx];
        if (h.action == Action.STOP) continue;
        if (h.x == x and h.y == y) return h;
    }
    return null;
}

fn dieAnimComplete(self: *Anim) void {
    _ = self;
    GameState.instance().state = GameState.PLAYING_DIED;
}

pub fn setRunnerDead() void {
    const runner = Runner.instance();
    runner.action = Action.DEAD;
    var anims = anim.Animations.instance();
    const deadAnim = anims.addAnimation(DIE_FRAMES, dieAnimComplete);
    _ = deadAnim;
    runner.anim = dieAnim;
    dieAnim.?.current_frame = 0;
    GameState.instance().state = GameState.WAIT;
    level.playSoundDie();
}

pub fn wave() void {
    const runner = Runner.instance();
    runner.anim = waveAnim;
}
