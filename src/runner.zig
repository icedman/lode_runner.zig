const std = @import("std");
const types = @import("types.zig");
const level = @import("level.zig");
const anim = @import("anim.zig");
const grd = @import("guard.zig");
const Allocator = std.mem.Allocator;

const Pos = types.Pos;
const Action = types.Action;
const State = types.State;
const Tile = types.Tile;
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

const DIG_FRAMES = 12;
const FILL_FRAMES = 32;
const DIE_FRAMES = 16;

const decGold = level.decGold;
const removeGold = grd.removeGold;

pub const Runner = struct {
    allocator: Allocator,
    pos: Pos = .{},
    state: u8 = State.OK_TO_MOVE,
    action: i16 = Action.UNKNOWN,
    animation: i16 = Action.UNKNOWN,
    lastLeftRight: i16 = Action.UNKNOWN,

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

    const lvl = Level.instance();
    const goldComplete = lvl.gold_count == 0;
    if (goldComplete and runner.pos.y == 0 and runner.pos.yOffset == 0) {
        _ = lvl.load() catch {};
        // std.debug.print("finished level!\n", .{});
    }
}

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
    var newShape: []const u8 = ""; //runner.shape;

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
        newShape = "runUpDn";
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
            newShape = "runUpDn";
        } else {
            // Action.FALL or Action.FALL_BAR
            if (y < maxTileY and map[x][y + 1].act == Tile.GUARD) {
                // const id = getGuardId(x, y + 1);
                // clamp yOffset to guard pos if needed (assumes guard has pos.yOffset)
                // const guardYOffset = getGuardPosYOffset(id);
                // if (yOffset > guardYOffset) yOffset = guardYOffset;
            }

            if (action == Action.FALL_BAR) {
                if (runner.lastLeftRight == Action.LEFT) {
                    newShape = "barLeft";
                } else {
                    newShape = "barRight";
                }
            } else {
                if (runner.lastLeftRight == Action.LEFT) {
                    newShape = "fallLeft";
                } else {
                    newShape = "fallRight";
                }
            }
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
        if (curToken == Tile.BAR) {
            newShape = "barLeft";
        } else {
            newShape = "runLeft";
        }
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
            // soundStop(soundFall);
            // soundPlay("down");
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
            // if (runner.action == Action.FALL) {
            //     soundStop(soundFall);
            //     soundPlay("down");
            // } else if (action == Action.FALL) {
            //     soundPlay(soundFall);
            // }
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
        // soundPlay("getGold");
        decGold();
        // if (playMode == PLAY_CLASSIC or playMode == PLAY_AUTO or playMode == PLAY_DEMO) {
        //     drawScore(SCORE_GET_GOLD);
        // } else {
        //     drawGold(1);
        // }
    }

    // check collision with guard
    checkCollision(x, y);
}

fn checkCollision(x: u16, y: u16) void {
    _ = x;
    _ = y;
    const runner = Runner.instance();
    const enemies = Enemies.instance();

    const rx: i16 = @as(i16, @intCast(runner.pos.x * types.tileWidth)) + runner.pos.xOffset;
    const ry: i16 = @as(i16, @intCast(runner.pos.y * types.tileHeight)) + runner.pos.yOffset;
    const tw6 = W2 + W4; // replace with sprite widths?
    const th6 = H2 + H4; // and heights?
    const twq: i32 = @as(i32, @intCast(tw6));
    const thq: i32 = @as(i32, @intCast(th6));
    for(0..enemies.count) |idx| {
        const g = &enemies.guards[idx];
        const gx: i16 = @as(i16, @intCast(g.pos.x * types.tileWidth)) + g.pos.xOffset;
        const gy: i16 = @as(i16, @intCast(g.pos.y * types.tileHeight)) + g.pos.yOffset;
        const dx: i32 = @as(i32, @intCast(rx - gx));
        const dy: i32 = @as(i32, @intCast(ry - gy));
        if (dx * dx < twq and dy * dy < thq) {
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
        map[h.x][h.y].c = ' ';
        map[h.x][h.y].act = Tile.EMPTY;
        fillHole(h);
    }
}

fn digHole(action: i16) void {
    std.debug.print("dig {}!\n", .{action});
    const runner = Runner.instance();
    var x: u16 = runner.pos.x;
    var y: u16 = runner.pos.y;

    var map = &Level.instance().tiles;
    // var holeShape;

    if (action == Action.DIG_LEFT) {
        x = runner.pos.x - 1;
        y = runner.pos.y;

        // runner.shape = "digLeft";
        // holeShape = "digHoleLeft";

    } else { //DIG RIGHT

        x = runner.pos.x + 1;
        y = runner.pos.y;

        // runner.shape = "digRight";
        // holeShape = "digHoleRight";
    }

    // soundPlay(soundDig);
    // map[x][y+1].bitmap.set({alpha:0}); //hide block (replace with digging image)
    var hole = &holes[hole_idx];
    hole_idx = @mod(hole_idx + 1, 16);

    var anims = anim.Animations.instance();
    const digAnim = anims.addAnimation(DIG_FRAMES, digHoleComplete);
    hole.x = x;
    hole.y = y + 1;
    hole.action = Action.DIGGING;
    if (digAnim) |an| {
        an.setData(hole);
        map[x][y + 1].c = '?';
    }
}

fn fillHoleComplete(self: *Anim) void {
    if (self.data) |data| {
        const h: *Hole = @ptrCast(@alignCast(data));
        var map = &Level.instance().tiles;
        const trapped = map[h.x][h.y].act;
        map[h.x][h.y].c = map[h.x][h.y].b;
        map[h.x][h.y].act = map[h.x][h.y].base;

        if (trapped == Tile.GUARD) {
            grd.guardReborn(h.x, h.y);
            const guard = grd.getGuardAt(h.x, h.y);
            std.debug.print("trapped {any}\n", .{guard});
        }
        if (trapped == Tile.RUNNER) {
            const runner = Runner.instance();
            std.debug.print("trapped {any}\n", .{runner});
        }
    }
}

fn fillHole(hole: *Hole) void {
    var anims = anim.Animations.instance();
    const holeObj = anims.addAnimation(FILL_FRAMES, fillHoleComplete);
    if (holeObj) |ho| {
        hole.action = Action.FILLING;
        ho.setData(hole);
        var map = &Level.instance().tiles;
        map[hole.x][hole.y].c = '.';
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
    _ = Level.instance().load() catch {};
}

pub fn setRunnerDead() void {
    const runner = Runner.instance();
    runner.action = Action.DEAD;
    var anims = anim.Animations.instance();
    const dieAnim = anims.addAnimation(DIE_FRAMES, dieAnimComplete);
    _ = dieAnim;
}
