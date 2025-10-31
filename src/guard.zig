const std = @import("std");
const types = @import("types.zig");
const level = @import("level.zig");
const runr = @import("runner.zig");
const anim = @import("anim.zig");
const Anim = anim.Anim;

const Allocator = std.mem.Allocator;

const Pos = types.Pos;
const Action = types.Action;
const State = types.State;
const Tile = types.Tile;
const Hole = types.Hole;
const Level = level.Level;
const Runner = runr.Runner;
const getHoleAt = runr.getHoleAt;
const randInt = types.randInt;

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

const REBORN_FRAMES = 32;
const CLIMB_OUT_FRAMES = 8;
const CLIMB_WAIT_FRAMES = 32;

const setRunnerDead = runr.setRunnerDead;
const checkGold = level.checkGold;

const _o = 12 * 3;
const DIE_ANIM_SEQUENCE = [_]u8{
    // die
    _o + 4,    _o + 5, _o + 6, _o + 7,
    Anim.STOP,
};

const REBORN_ANIM_SEQUENCE = [_]u8{
    // wait
    10,      10,        10,      10,      10,
    // reborn,
    _o + 8,  _o + 20,   _o + 21, _o + 23, _o + 23,
    _o + 23, Anim.STOP,
};

const movePolicy: [12][3]u8 = .{
    .{ 0, 0, 0 }, //* move_map is used to find *//
    .{ 0, 1, 1 }, //* wheather to move a enm   *//
    .{ 1, 1, 1 }, //* by indexing into it with *//
    .{ 1, 2, 1 }, //* enm_byte + num_enm +     *//
    .{ 1, 2, 2 }, //* set_num to get a byte.   *//
    .{ 2, 2, 2 }, //* then that byte is checked*//
    .{ 2, 2, 3 }, //* for !=0 and then decrmnt *//
    .{ 2, 3, 3 }, //* for next test until = 0  *//
    .{ 3, 3, 3 },
    .{ 3, 3, 4 },
    .{ 3, 4, 4 },
    .{ 4, 4, 4 },
};

var moveOffsetF: f32 = 0;
var moveOffset: usize = 0;
var moveId: usize = 0; //current guard id

var walkAnim: ?*Anim = null;
var climbAnim: ?*Anim = null;
var hangAnim: ?*Anim = null;
var fallAnim: ?*Anim = null;

pub const Guard = struct {
    pos: Pos = .{},
    reborn_pos: Pos = .{},
    holePos: Pos = .{},
    action: i16 = Action.UNKNOWN,
    animation: i16 = Action.UNKNOWN,
    hasGold: i16 = 0,
    lastLeftRight: i16 = Action.UNKNOWN,
    facing: i16 = Action.LEFT,
    anim: ?*Anim = null,
    die_pos: Pos = .{},
    die_anim: bool = false,

    pub fn reset(self: *Guard, pos: Pos) void {
        self.pos = pos;
        self.hasGold = 0;
        self.action = Action.UNKNOWN;
        self.lastLeftRight = Action.UNKNOWN;
        self.anim = walkAnim;
        self.die_anim = false;
    }
};

var enemies_instance: *Enemies = undefined;

pub const Enemies = struct {
    allocator: Allocator,
    guards: [8]Guard = undefined,
    count: usize = 0,

    pub fn init(allocator: Allocator) !*Enemies {
        const enemies = try allocator.create(Enemies);
        enemies_instance = enemies;
        enemies.* = .{
            .allocator = allocator,
        };
        return enemies;
    }

    pub fn deinit(self: *Enemies) void {
        self.allocator.destroy(self);
    }

    pub fn instance() *Enemies {
        return enemies_instance;
    }

    pub fn reset(self: *Enemies) void {
        self.count = 0;
        moveOffset = 0;
        moveId = 0;

        var anims = anim.Animations.instance();
        walkAnim = anims.addAnimation(4, null);
        const o: u8 = 12 * 3;
        if (walkAnim) |a| {
            a.loop = true;
            a.setSequence(([_]u8{ o + 0, o + 1, o + 2, o + 3 })[0..]);
        }
        climbAnim = anims.addAnimation(4, null);
        if (climbAnim) |a| {
            a.loop = true;
            a.setSequence(([_]u8{ o + 12, o + 13, o + 14, o + 15 })[0..]);
        }
        hangAnim = anims.addAnimation(4, null);
        if (hangAnim) |a| {
            a.loop = true;
            a.setSequence(([_]u8{ o + 16, o + 17, o + 18, o + 19 })[0..]);
        }
        fallAnim = anims.addAnimation(4, null);
        if (fallAnim) |a| {
            a.loop = true;
            a.setSequence(([_]u8{ o + 4, o + 5, o + 6, o + 7 })[0..]);
        }
    }
};

pub fn moveGuard() void {
    const enemies = Enemies.instance();
    var moves: usize = 0;

    const guardCount: usize = enemies.count;
    if (guardCount == 0) return; //no guard

    moveOffsetF += 0.35;
    if (moveOffsetF > 1) {
        moveOffset += 1;
        moveOffsetF -= 1;
    }
    if (moveOffset >= 3) moveOffset = 0;
    moves = movePolicy[guardCount][moveOffset]; // get next moves

    while (moves > 0) { // slows guard relative to runner
        moves -= 1;
        moveId += 1;
        if (moveId >= guardCount) moveId = 0;
        const curGuard = &enemies.guards[moveId];

        if (curGuard.action == Action.IN_HOLE or curGuard.action == Action.REBORN) {
            continue;
        }

        guardMoveStep(moveId, bestMove(moveId));
    }
}

pub fn guardMoveStep(id: usize, act: i16) void {
    var action = act;
    const enemies = Enemies.instance();
    const curGuard = &enemies.guards[id];

    var x = curGuard.pos.x;
    var xOffset = curGuard.pos.xOffset;
    var y = curGuard.pos.y;
    var yOffset = curGuard.pos.yOffset;

    var curToken: i16 = 0;
    var nextToken: i16 = 0;

    var centerX: i16 = Action.STOP;
    var centerY: i16 = Action.STOP;
    // var curShape, newShape;
    var stayCurrPos: bool = false;

    // curShape = newShape = curGuard.shape;

    var map = &Level.instance().tiles;

    if (curGuard.action == Action.CLIMB_OUT and action == Action.STOP) {
        curGuard.action = Action.STOP; //for level 16, 30, guard will stuck in hole
    }

    if (action == Action.UP or action == Action.DOWN or action == Action.FALL) {
        if (action == Action.UP) {
            nextToken = if (y > 0) map[x][y - 1].act else Tile.BLOCK;
            stayCurrPos = (y <= 0 or
                (nextToken) == Tile.BLOCK or
                nextToken == Tile.SOLID or nextToken == Tile.TRAP or
                nextToken == Tile.GUARD);

            if (yOffset <= 0 and stayCurrPos)
                action = Action.STOP;
        } else { //Action.DOWN or Action.FALL
            nextToken = if (y < maxTileY) map[x][y + 1].act else Tile.BLOCK;
            stayCurrPos = (y >= maxTileY or
                (nextToken) == Tile.BLOCK or
                nextToken == Tile.SOLID or nextToken == Tile.GUARD);

            if (action == Action.FALL and yOffset < 0 and map[x][y].base == Tile.BLOCK) {
                action = Action.IN_HOLE;
                stayCurrPos = true;
            } else {
                if (yOffset >= 0 and stayCurrPos)
                    action = Action.STOP;
            }
        }

        if (action != Action.STOP) {
            if (xOffset > 0) {
                centerX = Action.LEFT;
            } else if (xOffset < 0) {
                centerX = Action.RIGHT;
            }
        }
    }

    if (action == Action.LEFT or action == Action.RIGHT) {
        if (action == Action.LEFT) {
            // /* original source code from book
            // stayCurrPos = ( x <= 0 or
            //                 (nextToken = map[x-1][y].act) == BLOCK or
            //                 nextToken == SOLID or nextToken == TRAP or
            //                  nextToken == GUARD);
            // */
            // change check TRAP from base,
            // for support level 41==> runner in trap will cause guard move
            nextToken = if (x > 0) map[x - 1][y].act else Tile.BLOCK;
            stayCurrPos = (x <= 0 or
                (nextToken) == Tile.BLOCK or
                nextToken == Tile.SOLID or nextToken == Tile.GUARD or
                map[x - 1][y].base == Tile.TRAP);

            if (xOffset <= 0 and stayCurrPos)
                action = Action.STOP;
        } else { //Action.RIGHT
            // /* original source code from book
            // stayCurrPos = ( x >= maxTileX or
            //                 (nextToken = map[x+1][y].act) == BLOCK or
            //                 nextToken == SOLID or nextToken == TRAP or
            // nextToken == GUARD);
            // */
            // change check TRAP from base,
            // for support level 41==> runner in trap will cause guard move
            nextToken = if (x < maxTileX) map[x + 1][y].act else Tile.BLOCK;
            stayCurrPos = (x >= maxTileX or
                (nextToken) == Tile.BLOCK or
                nextToken == Tile.SOLID or nextToken == Tile.GUARD or
                map[x + 1][y].base == Tile.TRAP);

            if (xOffset >= 0 and stayCurrPos) {
                action = Action.STOP;
            }
        }

        if (action != Action.STOP) {
            if (yOffset > 0) {
                centerY = Action.UP;
            } else if (yOffset < 0) {
                centerY = Action.DOWN;
            }
        }
    }

    curToken = map[x][y].base;

    if (action == Action.UP) {
        yOffset -= yMove;

        if (stayCurrPos and yOffset < 0) {
            yOffset = 0; //stay on current position
        } else if (yOffset < -H2) { //move to y-1 position
            if (curToken == Tile.BLOCK or curToken == Tile.HLADR) {
                curToken = Tile.EMPTY; //in hole or hide laddr
            }
            map[x][y].act = curToken; //runner move to [x][y-1], so set [x][y].act to previous state
            y -= 1;
            yOffset = tileH + yOffset;
            if (map[x][y].act == Tile.RUNNER) {
                setRunnerDead(); //collision
            }
            //map[x][y].act = Tile.GUARD;
        }

        if (yOffset <= 0 and yOffset > -yMove) {
            dropGold(id); //decrease count
        }
        // newShape = "runUpDn";
    }

    if (centerY == Action.UP) {
        yOffset -= yMove;
        if (yOffset < 0) yOffset = 0; //move to center Y
    }

    if (action == Action.DOWN or action == Action.FALL or action == Action.IN_HOLE) {
        var holdOnBar: u8 = 0;
        if (curToken == Tile.BAR) {
            if (yOffset < 0) {
                holdOnBar = 1;
            } else if (action == Action.DOWN and y < maxTileY and map[x][y + 1].act != Tile.LADDR) {
                action = Action.FALL; //shape fixed: 2014/03/27
            }
        }

        yOffset += yMove;

        if (holdOnBar == 1 and yOffset >= 0) {
            yOffset = 0; //fall and hold on bar
            action = Action.FALL_BAR;
        }
        if (stayCurrPos and yOffset > 0) {
            yOffset = 0; //stay on current position
        } else if (yOffset > H2) { //move to y+1 position
            if (curToken == Tile.BLOCK or curToken == Tile.HLADR) {
                curToken = Tile.EMPTY; //in hole or hide laddr
            }
            map[x][y].act = curToken; //runner move to [x][y+1], so set [x][y].act to previous state
            y += 1;
            yOffset = yOffset - tileH;
            if (map[x][y].act == Tile.RUNNER) {
                setRunnerDead(); //collision
            }
            //map[x][y].act = GUARD;
        }
        if (action == Action.DOWN and yOffset >= 0 and yOffset < yMove) { //try drop gold
            dropGold(id); //decrease count
        }

        if (action == Action.IN_HOLE) { //check in hole or still falling
            if (yOffset < 0) {
                action = Action.FALL; //still falling
            } else { //fall into hole (yOffset MUST = 0)
                if (curGuard.hasGold > 0) {
                    if (map[x][y - 1].base == Tile.EMPTY) {
                        //drop gold above
                        addGold(x, y - 1);
                    } else {
                        checkGold(); //gold disappear
                    }
                }
                curGuard.hasGold = 0;

                if (getHoleAt(x, y)) |hole| {
                    var anims = anim.Animations.instance();
                    const waitAnim = anims.addAnimation(CLIMB_WAIT_FRAMES, climbWaitComplete);
                    if (waitAnim) |an| {
                        an.setData(hole);
                    }
                }
                // curGuard.sprite.on("animationend", function() { climbOut(id); });
                // soundPlay("trap");
                // if (curShape == "fallRight") {
                // newShape = "shakeRight";
                // } else {
                // newShape = "shakeLeft";
                // }
                // if(playMode == PLAY_CLASSIC or playMode == PLAY_AUTO or playMode == PLAY_DEMO) {
                // drawScore(SCORE_IN_HOLE);
                // } else {
                //  //for modem mode & edit mode
                //  //drawGuard(1); //only guard dead need add count
                // }
            }
        }

        if (action == Action.DOWN) {
            // newShape = "runUpDn";
        } else { //Action.FALL or Action.FALL_BAR
            if (action == Action.FALL_BAR) {
                if (curGuard.lastLeftRight == Action.LEFT) {
                    // newShape = "barLeft";
                } else {
                    // newShape = "barRight";
                }
            } else {
                // if (action == Action.FALL and curShape != "fallLeft" and curShape != "fallRight") {
                // if (curGuard.lastLeftRight == Action.LEFT) {
                // newShape = "fallLeft";
                // } else {
                // newShape = "fallRight";
                // }
                // }
            }
        }
    }

    if (centerY == Action.DOWN) {
        yOffset += yMove;
        if (yOffset > 0) {
            yOffset = 0; //move to center Y
        }
    }

    if (action == Action.LEFT) {
        xOffset -= xMove;

        if (stayCurrPos and xOffset < 0) {
            xOffset = 0; //stay on current position
        } else if (xOffset < -W2) { //move to x-1 position
            if (curToken == Tile.BLOCK or curToken == Tile.HLADR) {
                curToken = Tile.EMPTY; //in hole or hide laddr
            }
            map[x][y].act = curToken; //runner move to [x-1][y], so set [x][y].act to previous state
            x -= 1;
            xOffset = tileW + xOffset;
            if (map[x][y].act == Tile.RUNNER) {
                setRunnerDead(); //collision
            }
            //map[x][y].act = GUARD;
        }
        if (xOffset <= 0 and xOffset > -xMove) {
            dropGold(id); //try to drop gold
        }
        if (curToken == Tile.BAR) {
            // newShape = "barLeft";
        } else {
            // newShape = "runLeft";
        }
    }

    if (centerX == Action.LEFT) {
        xOffset -= xMove;
        if (xOffset < 0) {
            xOffset = 0; //move to center X
        }
    }

    if (action == Action.RIGHT) {
        xOffset += xMove;

        if (stayCurrPos and xOffset > 0) {
            xOffset = 0; //stay on current position
        } else if (xOffset > W2) { //move to x+1 position
            if (curToken == Tile.BLOCK or curToken == Tile.HLADR) {
                curToken = Tile.EMPTY; //in hole or hide laddr
            }
            map[x][y].act = curToken; //runner move to [x+1][y], so set [x][y].act to previous state
            x += 1;
            xOffset = xOffset - tileW;
            if (map[x][y].act == Tile.RUNNER) {
                setRunnerDead(); //collision
            }
            //map[x][y].act = GUARD;
        }
        if (xOffset >= 0 and xOffset < xMove) {
            dropGold(id);
        }
        if (curToken == Tile.BAR) {
            // newShape = "barRight";
        } else {
            // newShape = "runRight";
        }
    }

    if (centerX == Action.RIGHT) {
        xOffset += xMove;
        if (xOffset > 0) {
            xOffset = 0; //move to center X
        }
    }

    //if(curGuard == Action.CLIMB_OUT) action == Action.CLIMB_OUT;

    if (action == Action.STOP) {
        if (curGuard.action != Action.STOP) {
            // curGuard.sprite.stop();
            if (curGuard.action != Action.CLIMB_OUT) {
                curGuard.action = Action.STOP;
            }
        }
    } else {
        if (curGuard.action == Action.CLIMB_OUT) action = Action.CLIMB_OUT;
        // curGuard.sprite.x = (x * tileW + xOffset) * tileScale | 0;
        // curGuard.sprite.y = (y * tileH + yOffset) * tileScale | 0;
        curGuard.pos = .{ .x = x, .y = y, .xOffset = xOffset, .yOffset = yOffset };
        // if (curShape != newShape) {
        // curGuard.sprite.gotoAndPlay(newShape);
        // curGuard.shape = newShape;
        // }
        if (action != curGuard.action) {
            // curGuard.sprite.play();
        }
        curGuard.action = action;
        if (action == Action.LEFT or action == Action.RIGHT) {
            curGuard.lastLeftRight = action;
        }
    }
    map[x][y].act = Tile.GUARD;

    // Check to get gold and carry
    if (map[x][y].base == Tile.GOLD and curGuard.hasGold == 0 and
        ((xOffset == 0 and yOffset >= 0 and yOffset < H4) or
            (yOffset == 0 and xOffset >= 0 and xOffset < W4) or
            (y < maxTileY and map[x][y + 1].base == Tile.LADDR and yOffset < H4) // gold above laddr
        ))
    {
        curGuard.hasGold = @as(i16, @intCast(randInt(0, 26) + 14)); //14 - 39
        // if (playMode == PLAY_AUTO or playMode == PLAY_DEMO) {
        //                   getDemoGold(curGuard);
        //               }
        // if(recordMode) {
        // processRecordGold(curGuard);
        // }
        removeGold(x, y);
        //debug ("get, (x,y) = " + x + "," + y + ", offset = " + xOffset);
    }

    //check collision again
    //checkCollision(runner.pos.x, runner.pos.y);

    // update animation
    const nextAnim: ?*Anim = switch (curGuard.action) {
        Action.RIGHT, Action.LEFT => blk: {
            if (curToken == Tile.BAR) {
                break :blk hangAnim;
            }
            break :blk walkAnim;
        },
        Action.UP, Action.DOWN => climbAnim,
        Action.IN_HOLE, Action.FALL, Action.FALL_BAR => fallAnim,
        else => blk: {
            if (curToken == Tile.BAR) {
                hangAnim.?.ticks = 0;
                break :blk hangAnim;
            }
            if (curToken == Tile.LADDR) {
                climbAnim.?.ticks = 0;
                break :blk climbAnim;
            }
            break :blk walkAnim;
        },
    };

    if (curGuard.anim != nextAnim) {
        curGuard.anim = nextAnim;
    }

    curGuard.facing = switch (curGuard.action) {
        Action.LEFT => Action.LEFT,
        Action.RIGHT => Action.RIGHT,
        else => curGuard.facing,
    };
}

var bestPath: i16 = 0;
var bestRating: i16 = 0;
var curRating: i16 = 0;
var leftEnd: u16 = 0;
var rightEnd: u16 = 0;
var startX: u16 = 0;
var startY: u16 = 0;

pub fn bestMove(id: usize) i16 {
    bestPath = 0;
    bestRating = 0;
    curRating = 0;
    leftEnd = 0;
    rightEnd = 0;
    startX = 0;
    startY = 0;

    const enemies = Enemies.instance();
    var guarder = &enemies.guards[id];
    var x = guarder.pos.x;
    const y = guarder.pos.y;
    const yOffset = guarder.pos.yOffset;

    var curToken: i16 = 0;
    var nextBelow: i16 = 0;
    var nextMove: i16 = 0;

    var checkSameLevelOnly: bool = false;

    const map = &Level.instance().tiles;
    curToken = map[x][y].base;

    if (guarder.action == Action.CLIMB_OUT) { //climb from hole
        if (guarder.pos.y == guarder.holePos.y) {
            return (Action.UP);
        } else {
            checkSameLevelOnly = true;
            if (guarder.pos.x != guarder.holePos.x) { //out of hole
                guarder.action = Action.LEFT;
            }
        }
    }

    if (!checkSameLevelOnly) {

        //****** next check to see if enm must fall. if so ***********/
        //****** return e_fall and skip the rest.          ***********/

        if (curToken == Tile.LADDR or (curToken == Tile.BAR and yOffset == 0)) { //ladder & bar
            //* no guard fall */
        } else if (yOffset < 0) { //no laddr & yOffset < 0 ==> falling
            return (Action.FALL);
        } else if (y < maxTileY) {
            nextBelow = map[x][y + 1].act;

            if ((nextBelow == Tile.EMPTY or nextBelow == Tile.RUNNER)) {
                return (Action.FALL);
            } else if (nextBelow == Tile.BLOCK or nextBelow == Tile.SOLID or
                nextBelow == Tile.GUARD or nextBelow == Tile.LADDR)
            {
                //* no guard fall */
            } else {
                return (Action.FALL);
            }
        }
    }

    //******* next check to see if palyer on same floor *********/
    //******* and whether enm can get him. Ignore walls *********/

    const runner = Runner.instance();
    const runnerX = runner.pos.x;
    const runnerY = runner.pos.y;

    // if ( y == runnerY ) { // same floor with runner
    if (y == runnerY and runner.action != Action.FALL) { //case : guard on laddr and falling => don't catch it
        while (x != runnerX) {
            if (y < maxTileY) {
                nextBelow = map[x][y + 1].base;
            } else {
                nextBelow = Tile.SOLID;
            }

            curToken = map[x][y].base;

            if (curToken == Tile.LADDR or curToken == Tile.BAR or // go through
                nextBelow == Tile.SOLID or nextBelow == Tile.LADDR or
                nextBelow == Tile.BLOCK or map[x][y + 1].act == Tile.GUARD or //fixed: must check map[].act with guard (for support champLevel:43)
                nextBelow == Tile.BAR or nextBelow == Tile.GOLD) //add BAR & GOLD for support level 92
            {
                if (x < runnerX) { // guard left to runner
                    x += 1;
                } else if (x > runnerX) {
                    x -= 1; // guard right to runner
                }
            } else {
                break;
            } // exit loop with closest x if no path to runner
        }

        if (x == runnerX) // scan for a path ignoring walls is a success
        {
            if (guarder.pos.x < runnerX) { //if left of man go right else left
                nextMove = Action.RIGHT;
            } else if (guarder.pos.x > runnerX) {
                nextMove = Action.LEFT;
            } else { // guard X = runner X
                if (guarder.pos.xOffset < runner.pos.xOffset) {
                    nextMove = Action.RIGHT;
                } else {
                    nextMove = Action.LEFT;
                }
            }
            return (nextMove);
        }
    } // if ( y == runnerY ) { ...

    //********** If can't reach man on current level, then scan floor *********/
    //********** (ignoring walls) and look up and down for best move  *********/

    return scanFloor(id);
}

pub fn scanFloor(id: usize) i16 {
    var x: u16 = 0;
    var y: u16 = 0;
    var curToken: i16 = 0;
    var curPath: i16 = 0;
    var nextBelow: i16 = 0;

    const enemies = Enemies.instance();
    // const runner = Runner.instance();
    // const runnerY = runner.pos.y;

    const map = &Level.instance().tiles;

    x = enemies.guards[id].pos.x;
    startX = x;
    y = enemies.guards[id].pos.y;
    startY = y;

    bestRating = 255; // start with worst rating
    curRating = 255;
    bestPath = Action.STOP;

    //****** get ends for search along floor ******/

    while (x > 0) { //get left end first
        curToken = map[x - 1][y].act;
        if (curToken == Tile.BLOCK or curToken == Tile.SOLID) {
            break;
        }
        nextBelow = if (x > 0 and y < maxTileY) map[x - 1][y + 1].base else Tile.BLOCK;
        if (curToken == Tile.LADDR or curToken == Tile.BAR or y >= maxTileY or
            y < maxTileY and ((nextBelow) == Tile.BLOCK or
                nextBelow == Tile.SOLID or nextBelow == Tile.LADDR))
        {
            x -= 1;
        } else {
            x -= 1; // go on left anyway
            break;
        }
    }

    leftEnd = x;
    x = startX;
    while (x < maxTileX) { // get right end next
        curToken = map[x + 1][y].act;
        if (curToken == Tile.BLOCK or curToken == Tile.SOLID) {
            break;
        }
        nextBelow = if (x < maxTileX and y < maxTileY) map[x + 1][y + 1].base else Tile.BLOCK;
        if (curToken == Tile.LADDR or curToken == Tile.BAR or y >= maxTileY or
            y < maxTileY and ((nextBelow) == Tile.BLOCK or
                nextBelow == Tile.SOLID or nextBelow == Tile.LADDR))
        {
            x += 1;
        } else { // go on right anyway
            x += 1;
            break;
        }
    }

    rightEnd = x;

    //******* Do middle scan first for best rating and direction *******/

    x = startX;
    nextBelow = if (y < maxTileY) map[x][y + 1].base else Tile.BLOCK;
    if (y < maxTileY and
        (nextBelow) != Tile.BLOCK and nextBelow != Tile.SOLID)
    {
        _ = scanDown(x, Action.DOWN);
    }

    if (map[x][y].base == Tile.LADDR) {
        _ = scanUp(x, Action.UP);
    }

    //******* next scan both sides of floor for best rating *******/

    curPath = Action.LEFT;
    x = leftEnd;

    while (true) {
        if (x == startX) {
            if (curPath == Action.LEFT and rightEnd != startX) {
                curPath = Action.RIGHT;
                x = rightEnd;
            } else break;
        }
        nextBelow = if (y < maxTileY) map[x][y + 1].base else Tile.BLOCK;
        if (y < maxTileY and
            (nextBelow) != Tile.BLOCK and nextBelow != Tile.SOLID)
        {
            _ = scanDown(x, curPath);
        }

        if (map[x][y].base == Tile.LADDR) {
            _ = scanUp(x, curPath);
        }

        if (curPath == Action.LEFT) {
            x += 1;
        } else {
            x -= 1;
        }
    }

    return (bestPath);
}

pub fn scanUp(x: u16, curPath: i16) i16 {
    var y: u16 = 0;
    var nextBelow: i16 = 0; //curRating;

    const runner = Runner.instance();
    const runnerY = runner.pos.y;

    y = startY;

    const map = &Level.instance().tiles;

    while (y > 0 and map[x][y].base == Tile.LADDR) { // while can go up
        y -= 1;
        if (x > 0) { // if not at left edge check left side
            nextBelow = if (x > 0 and y < maxTileY) map[x - 1][y + 1].base else Tile.BLOCK;
            if (nextBelow == Tile.BLOCK or
                nextBelow == Tile.SOLID or nextBelow == Tile.LADDR or
                map[x - 1][y].base == Tile.BAR) // can move left
            {
                if (y <= runnerY) // no need to go on
                    break; // already above runner
            }
        }

        if (x < maxTileX) { // if not at right edge check right side
            nextBelow = if (x < maxTileX and y < maxTileY) map[x + 1][y + 1].base else Tile.BLOCK;
            if (nextBelow == Tile.BLOCK or
                nextBelow == Tile.SOLID or nextBelow == Tile.LADDR or
                map[x + 1][y].base == Tile.BAR) // can move right
            {
                if (y <= runnerY)
                    break;
            }
        }
        //--y;
    } // end while ( y > 0 and laddr up) scan up

    if (y == runnerY) { // update best rating and direct.
        // huh!!
        curRating = @as(i16, @intCast(@abs(@as(i16, @intCast(startX)) - @as(i16, @intCast(x)))));
        //if ( (curRating = runnerX - x) < 0) // BUG from original book ? (changed by Simon)
        //curRating = -curRating; //ABS
    } else if (y > runnerY) {
        curRating = @as(i16, @intCast(y - runnerY + 200)); // position below runner
    } else {
        curRating = @as(i16, @intCast(runnerY - y + 100)); // position above runner
    }
    if (curRating < bestRating) {
        bestRating = curRating;
        bestPath = curPath;
    }
    return 0;
}

pub fn scanDown(x: u16, curPath: i16) i16 {
    var y: u16 = 0;
    var nextBelow: i16 = 0; //curRating;

    const runner = Runner.instance();
    const runnerY = runner.pos.y;

    y = startY;

    const map = &Level.instance().tiles;

    nextBelow = if (y < maxTileY) map[x][y + 1].base else Tile.BLOCK;
    while (y < maxTileY and (nextBelow) != Tile.BLOCK and
        nextBelow != Tile.SOLID) // while no floor below ==> can move down
    {
        if (map[x][y].base != Tile.EMPTY and map[x][y].base != Tile.HLADR) { // if not falling ==> try move left or right
            //************************************************************************************
            // 2014/04/14 Add check  "map[x][y].base != HLADR_T" for support
            // champLevel 19: a guard in hole with h-ladder can run left after dig the left hole
            //************************************************************************************
            if (x > 0) { // if not at left edge check left side
                nextBelow = if (x > 0 and y < maxTileY) map[x - 1][y + 1].base else Tile.BLOCK;
                if ((nextBelow) == Tile.BLOCK or
                    nextBelow == Tile.LADDR or nextBelow == Tile.SOLID or
                    map[x - 1][y].base == Tile.BAR) // can move left
                {
                    if (y >= runnerY) // no need to go on
                        break; // already below runner
                }
            }

            if (x < maxTileX) // if not at right edge check right side
            {
                nextBelow = if (x < maxTileX and y < maxTileY) map[x + 1][y + 1].base else Tile.BLOCK;
                if ((nextBelow) == Tile.BLOCK or
                    nextBelow == Tile.LADDR or nextBelow == Tile.SOLID or
                    map[x + 1][y].base == Tile.BAR) // can move right
                {
                    if (y >= runnerY)
                        break;
                }
            }
        } // end if not falling
        y += 1; // go to next level down
    } // end while ( y < maxTileY ... ) scan down

    if (y == runnerY) { // update best rating and direct.
        curRating = @as(i16, @intCast(@abs(@as(i16, @intCast(startX)) - @as(i16, @intCast(x)))));
        // if ( (curRating = runnerX - x) < 0) //BUG from original book ? (changed by Simon)
        // curRating = -curRating; //ABS
    } else if (y > runnerY) {
        curRating = @as(i16, @intCast(y - runnerY + 200)); // position below runner
    } else {
        curRating = @as(i16, @intCast(runnerY - y + 100)); // position above runner
    }

    if (curRating < bestRating) {
        bestRating = curRating;
        bestPath = curPath;
    }
    return 0;
}

fn climbWaitComplete(self: *Anim) void {
    if (self.data) |data| {
        const h: *Hole = @ptrCast(@alignCast(data));
        if (getGuardAt(h.x, h.y)) |g| {
            g.action = Action.CLIMB_OUT;
            g.holePos = g.pos;
        }
    }
    var anims = anim.Animations.instance();
    const climbOutAnim = anims.addAnimation(CLIMB_OUT_FRAMES, climbOutComplete);
    if (climbOutAnim) |an| {
        an.on_animate = climbOutAnimate;
    }
}

fn climbOutAnimate(self: *Anim) void {
    if (self.data) |data| {
        const h: *Hole = @ptrCast(@alignCast(data));
        if (getGuardAt(h.x, h.y)) |g| {
            g.pos.xOffset = 0;
        }
    }
}

fn climbOutComplete(self: *Anim) void {
    _ = self;
}

pub fn getGuardAt(x: u16, y: u16) ?*Guard {
    var enemies = Enemies.instance();
    for (0..enemies.count) |idx| {
        const g = &enemies.guards[idx];
        if (g.pos.x == x and g.pos.y == y) return g;
    }
    return null;
}

fn dropGold(id: usize) void {
    var enemies = Enemies.instance();
    const curGuard = &enemies.guards[id];
    var nextToken: i16 = 0;

    const map = &Level.instance().tiles;

    if (curGuard.hasGold > 1) {
        curGuard.hasGold -= 1; // count > 1,  don't drop it only decrease count
        return;
    }

    if (curGuard.hasGold == 1) {
        const x = curGuard.pos.x;
        const y = curGuard.pos.y;
        nextToken = if (y < maxTileY) map[x][y + 1].base else Tile.BLOCK;
        if (map[x][y].base == Tile.EMPTY and (y >= maxTileY or
            ((nextToken) == Tile.BLOCK or
                nextToken == Tile.SOLID or nextToken == Tile.LADDR)))
        {
            addGold(x, y);
            curGuard.hasGold = -1; //for record play action always use value = -1
            //curGuard.hasGold =  -(((Math.random()*10)+1)|0); //-1 ~ -10; //waiting time for get gold
        }
        return;
    }
    if (curGuard.hasGold < 0) {
        curGuard.hasGold += 1; //wait, don't get gold till count = 0
        //loadingTxt.text = "(" + id + ") = " + curGuard.hasGold;
    }
}

pub fn addGold(x: u16, y: u16) void {
    var map = &Level.instance().tiles;
    map[x][y].base = Tile.GOLD;
    map[x][y].c = '$';
}

pub fn removeGold(x: u16, y: u16) void {
    var map = &Level.instance().tiles;
    map[x][y].base = Tile.EMPTY;
    map[x][y].c = ' ';
}

fn bornRndX_get() u16 {
    return @as(u16, @intCast(randInt(0, maxTileX)));
}

pub fn guardReborn(x: u16, y: u16) void {
    // for instances where gold isn't correctly dropped
    // or disappears - check recount
    checkGold();

    const map = &Level.instance().tiles;
    const g = getGuardAt(x, y);
    if (g) |curGuard| {
        var bornY: u16 = 1; //start on line 2
        var bornX: u16 = bornRndX_get();
        const rndStart = bornX;

        while (map[bornX][bornY].act != Tile.EMPTY) { //BUG FIXED for level 115 (can not reborn at bornX=27)
            bornX = bornRndX_get();
            if (bornX == rndStart) {
                bornY += 1;
            }
        }

        const has_gold = curGuard.hasGold;
        const die_pos = curGuard.pos;

        curGuard.reset(.{ .x = bornX, .y = bornY, .xOffset = 0, .yOffset = 0 });
        curGuard.die_pos = die_pos;
        curGuard.hasGold = has_gold;
        curGuard.action = Action.REBORN;

        var anims = anim.Animations.instance();
        const rebornAnim = anims.addAnimation(REBORN_FRAMES, rebornComplete);
        if (rebornAnim) |an| {
            an.setData(curGuard);
        }

        const dieAnim = anims.addAnimation(12, dieAnimComplete);
        if (dieAnim) |an| {
            an.setData(curGuard);
            curGuard.die_anim = true;
            curGuard.anim = dieAnim;
            an.setSequence(DIE_ANIM_SEQUENCE[0..]);
        }
    }
}

fn dieAnimComplete(self: *Anim) void {
    if (self.data) |data| {
        const g: *Guard = @ptrCast(@alignCast(data));
        g.die_anim = false;
        var anims = anim.Animations.instance();
        const rebornAnim = anims.addAnimation(24, null);
        if (rebornAnim) |an| {
            g.anim = rebornAnim;
            an.setSequence(REBORN_ANIM_SEQUENCE[0..]);
        }
    }
}

fn rebornComplete(self: *Anim) void {
    if (self.data) |data| {
        const g: *Guard = @ptrCast(@alignCast(data));
        g.action = Action.UNKNOWN;
        g.anim = null;
    }
}
