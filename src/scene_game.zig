const std = @import("std");
pub const game = @import("game");
pub const za = @import("za");

const types = @import("types.zig");
const lvl = @import("level.zig");
const grd = @import("guard.zig");
const runnr = @import("runner.zig");
const scene_menu = @import("scene_menu.zig");
const state = @import("state.zig");
const anim = @import("anim.zig");

const Level = lvl.Level;
const Runner = runnr.Runner;
const Guard = grd.Guard;
const Enemies = grd.Enemies;
const Animations = anim.Animations;
const Action = types.Action;
const Tile = types.Tile;
const GameState = state.GameState;
const getHoleAt = runnr.getHoleAt;
const getGuardAt = grd.getGuardAt;

const randInt = types.randInt;

const Image = game.image.Image;
const ImageRect = game.image.ImageRect;
const SceneError = game.scene.SceneError;

var scene_instance: *Scene = undefined;
var scene_created = false;

var game_state: *state.GameState = undefined;
var level: *Level = undefined;
var enemies: *Enemies = undefined;
var runner: *Runner = undefined;
var anims: *Animations = undefined;
var load_runner_init = false;
var long_press_b: f32 = 0;

const Context = game.context.ContextStack;

const Vec3 = za.Vec3;
const Allocator = std.mem.Allocator;
const ArrayList = std.ArrayList;

const STARTUP_WAIT_FRAMES = 3;
const WIN_WAIT_FRAMES = 64;
const DIE_WAIT_FRAMES = 16;
const WIN_WAIT_SECONDS = 15;

const SceneData = struct {
    id: usize = 0,

    virtual_offset: Vec3 = Vec3.zero(),
    map_offset: Vec3 = Vec3.zero(),
    current_offset: Vec3 = Vec3.zero(),
};

pub const Scene = game.scene.Scene(SceneData);

const Sound = game.sound.Sound;
var tileset: Image = undefined;
var spritesheet: Image = undefined;
var sheets_loaded: bool = false;

fn initLodeRunner(allocator: Allocator) !void {
    game_state = state.GameState.instance();
    anims = try Animations.init(allocator);
    enemies = try Enemies.init(allocator);
    runner = try Runner.init(allocator);
}

fn cleanupLodeRunner() void {
    level.deinit();
    runner.deinit();
    enemies.deinit();
    anims.deinit();
}

fn init(self: *Scene) !void {
    const allocator = self.allocator;

    initLodeRunner(allocator) catch {};
    const engine = game.engine.instance();

    if (!sheets_loaded) {
        tileset = engine.platform.loadImage("assets/images/tileset.png") catch {
            return SceneError.OutOfMemory;
        };
        spritesheet = engine.platform.loadImage("assets/images/characters.png") catch {
            return SceneError.OutOfMemory;
        };
        sheets_loaded = true;
    }

    runnr.loadRunnerSounds(engine) catch {
        return SceneError.OutOfMemory;
    };
    lvl.loadLevelSounds(engine) catch {
        return SceneError.OutOfMemory;
    };

    const data = try allocator.create(SceneData);
    if (self.data) |d| {
        data.* = d.*;
    }

    self.data = data;

    level = try Level.init(allocator, game_state.pack, game_state.level);
}

fn enter(self: *Scene) game.scene.SceneError!void {
    _ = self;
    game_state.newGame();
    game_state.scene = GameState.SCENE_GAME;
}

fn leave(self: *Scene) void {
    _ = self;
    lvl.stopLevelSounds();
}

fn startPlaying(self: *anim.Anim) void {
    _ = self;
    game_state.state = GameState.PLAYING_INTRO;
}

fn playBackgroundMusic(self: *anim.Anim) void {
    _ = self;
    game_state.state = GameState.PLAYING;
    lvl.playSoundGamePlay();
}

fn restartAfterDying(self: *anim.Anim) void {
    _ = self;
    game_state.state = GameState.START_LEVEL;
}

fn update(self: *Scene, delta: f32) !void {
    const engine = game.engine.instance();

    anims.update(delta);

    if (engine.input.isActionDown("dig_left")) {
        long_press_b += delta;
    } else {
        long_press_b = 0;
    }
    if (long_press_b > 3.0 or engine.input.wasButtonPressed(game.input.Button.INPUT_KEY_Q)) {
        // const scene = try scene_menu.createScene(self.allocator);
        // engine.setScene(@ptrCast(scene));
        var an = anim.Anim{};
        restartAfterDying(&an);
    }

    // process state
    switch (game_state.state) {
        GameState.WAIT => {
            return;
        },
        GameState.WAIT_NEXT => {
            if (engine.input.wasActionPressed("dig_left") or
                engine.input.wasActionPressed("dig_right"))
            {
                anim.Animations.instance().clear();
                var a = anim.Anim{};
                winAnimComplete(&a);
            }
            return;
        },
        GameState.START_GAME => {
            // reset lives.. etc..
            level.source = game_state.pack;
            level.level = game_state.level;
            game_state.state = GameState.START_LEVEL;
            updateCamera(self);
            return;
        },
        GameState.START_LEVEL => {
            game_state.save() catch {};
            _ = try level.load();
            updateCamera(self);
            game_state.state = GameState.WAIT;
            const ans = anim.Animations.instance();
            _ = ans.addAnimation(STARTUP_WAIT_FRAMES, startPlaying).?.inSeconds();
            _ = ans.addAnimation(13, playBackgroundMusic).?.inSeconds();
            lvl.playSoundIntro();
            return;
        },
        GameState.PLAYING, GameState.PLAYING_INTRO => {
            // enemies.count = 0;
            // ...
        },
        GameState.PLAYING_DIED => {
            game_state.state = GameState.START_GAME;
            return;
        },
        else => {},
    }

    var input: i16 = runner.lastLeftRight;
    // var input: i16 = Action.UNKNOWN;
    runner.lastLeftRight = Action.UNKNOWN;
    if (engine.input.isActionDown("left")) {
        input = Action.LEFT;
        runner.lastLeftRight = Action.LEFT;
    }
    if (engine.input.isActionDown("right")) {
        input = Action.RIGHT;
        runner.lastLeftRight = Action.RIGHT;
    }
    if (engine.input.isActionDown("dig_left")) {
        input = Action.DIG_LEFT;
    }
    if (engine.input.isActionDown("dig_right")) {
        input = Action.DIG_RIGHT;
    }
    if (engine.input.isActionDown("up")) {
        input = Action.UP;
        // runner.lastLeftRight = Action.UP;
    }
    if (engine.input.isActionDown("down")) {
        input = Action.DOWN;
        // runner.lastLeftRight = Action.DOWN;
    }

    if (runner.action == Action.DEAD) {
        // we're dead.. wait for respawn
        return;
    }

    {
        // win?
        const lv = Level.instance();
        const gold_complete = lv.gold_count == 0;
        const done = (gold_complete and runner.pos.y == 0 and runner.pos.yOffset == 0 and runner.in_hladder and runner.action == Action.UP);
        if (done) {
            runner.action = Action.DEAD;
            game_state.state = GameState.WAIT_NEXT;
            const ans = anim.Animations.instance();
            _ = ans.addAnimation(WIN_WAIT_SECONDS, winAnimComplete).?.inSeconds();
            lvl.playSoundOutro();
            _ = lv.loadScene(0) catch {};
            runnr.wave();
            for (0..20) |_| {
                updateCamera(self);
            }
            return;
        }
    }

    runnr.moveRunner(input);
    grd.moveGuard();

    updateCamera(self);
}

fn updateCamera(self: *Scene) void {
    const engine = game.engine.instance();

    // camera
    const renderer = &engine.renderer;
    const virtual_width: f32 = 400;
    const virtual_height: f32 = 240;
    const virtual_x: f32 = @as(f32, @floatFromInt(renderer.screen.width)) / 2 - virtual_width / 2;
    const virtual_y: f32 = @as(f32, @floatFromInt(renderer.screen.height)) / 2 - virtual_height / 2;

    const map_width: f32 = 16 * @as(f32, @floatFromInt(level.width));
    const map_height: f32 = 16 * @as(f32, @floatFromInt(level.height));

    const diff_x: f32 = virtual_width - map_width;
    const diff_y: f32 = virtual_height - map_height;
    const center_x: f32 = virtual_width / 2 - map_width / 2;
    const center_y: f32 = virtual_height / 2 - map_height / 2;
    var map_x = center_x;
    var map_y = center_y;

    if (runner.pos.x < 28 / 3) {
        map_x -= diff_x / 2;
    } else if (runner.pos.x > 28 - (28 / 3)) {
        map_x += diff_x / 2;
    }
    if (runner.pos.y < 16 / 3) {
        map_y -= diff_y / 2;
        map_y += 16;
    } else if (runner.pos.y > 16 - (16 / 3)) {
        map_y += diff_y / 2;
        map_y -= 10;
    }
    if (self.data) |data| {
        data.virtual_offset = Vec3.new(virtual_x, virtual_y, 0);
        data.map_offset = Vec3.new(map_x, map_y, 0);
        if (level.first_render) {
            // todo implement a proper game state
            data.current_offset = data.virtual_offset.add(data.map_offset);
            level.first_render = false;
        } else {
            data.current_offset = data.current_offset.lerp(data.virtual_offset.add(data.map_offset), 0.1);
        }
    }
}

fn winAnimComplete(self: *anim.Anim) void {
    _ = self;
    const lv = Level.instance();
    _ = lv.setNext() catch {};
    game_state.state = GameState.START_LEVEL;
    game_state.level = lv.level;
}

fn toSpriteIndex(base: i16) usize {
    return switch (base) {
        Tile.BLOCK => 0,
        Tile.SOLID => 1,
        Tile.LADDR => 2,
        Tile.BAR => 3,
        Tile.GOLD => 6,
        Tile.GUARD => 7,
        Tile.RUNNER => 8,
        Tile.TRAP => 0,
        Tile.TRAP_REVEALED => 4,
        else => 18,
    };
}

fn draw(self: *Scene, ctx: *Context) game.scene.SceneError!void {
    const engine = game.engine.instance();
    const renderer = &engine.renderer;

    const TW = 16; //types.tileWidth;

    if (self.data) |data| {
        // try ctx.save();
        // ctx.translate(data.virtual_offset.x(), data.virtual_offset.y(), 0);
        // ctx.setColor(.{ .r = 255, .g = 255, .b = 255 });
        // renderer.drawRectangle(ctx, Vec3.new(0, 0, 0), Vec3.new(400, 240, 0));
        // ctx.restore();

        try ctx.save();

        ctx.translate(@floor(data.current_offset.x()), @floor(data.current_offset.y()), 0);

        ctx.setColor(.{ .r = 255, .g = 255, .b = 255 });

        // draw map
        for (0..level.height+1) |y| {
            for (0..level.width) |x| {
                const t = if (y == level.height) lvl.MapTile{
                    .base = Tile.SOLID, 
                } else level.tiles[x][y];
                if (t.base == Tile.EMPTY) continue;
                if (t.base == Tile.HLADR) continue;
                const v1 = Vec3.new(@as(f32, @floatFromInt(TW * x)), @as(f32, @floatFromInt(TW * y)), 0);
                try ctx.save();
                ctx.translate(v1.x(), v1.y(), 0);

                var tile_idx = toSpriteIndex(t.base);
                if (t.base == Tile.TRAP and t.c == ' ') {
                    tile_idx = toSpriteIndex(Tile.TRAP_REVEALED);
                }

                if (t.a) |a| {
                    tile_idx = a.getSequenceIndex();
                }

                renderer.drawImageRect(ctx, Vec3.new(0, 0, 0), Vec3.new(TW, TW, 0), ImageRect.fromImage(
                    tileset,
                    16,
                    16,
                    tile_idx,
                ));

                ctx.restore();
            }
        }

        // guards
        for (0..enemies.count) |idx| {
            const g = &enemies.guards[idx];
            const gpos = if (g.die_anim) g.die_pos else g.pos;

            // if (g.action == Action.REBORN) continue;
            const x = gpos.x;
            const y = gpos.y;
            const xo = @as(f32, @floatFromInt(gpos.xOffset)) * 16 / 44;
            const yo = @as(f32, @floatFromInt(gpos.yOffset)) * 16 / 44;
            const v1 = Vec3.new(@as(f32, @floatFromInt(TW * x)), @as(f32, @floatFromInt(TW * y)), 0);
            const v2 = Vec3.new(xo, yo, 0);
            try ctx.save();
            ctx.translate(v1.x(), v1.y(), 0);
            ctx.translate(v2.x(), v2.y(), 0);

            var sprite_idx: u8 = 0;
            if (g.anim) |a| {
                sprite_idx = a.getSequenceIndex();
            }

            const face: f32 = switch (g.facing) {
                Action.LEFT => 1,
                Action.RIGHT => -1,
                else => 1,
            };
            const off: f32 = if (face < 0) TW else 0;
            renderer.drawImageRect(ctx, Vec3.new(off, 0, 0), Vec3.new(off + TW * face, TW, 0), ImageRect.fromImage(
                spritesheet,
                16,
                16,
                sprite_idx,
            ));
            ctx.restore();
        }

        // draw runner
        {
            const x = runner.pos.x;
            const y = runner.pos.y;
            const xo = @as(f32, @floatFromInt(runner.pos.xOffset)) * 16 / 44;
            const yo = @as(f32, @floatFromInt(runner.pos.yOffset)) * 16 / 44;
            // const t = level.tiles[x][y];
            // std.debug.print("{c}\n", .{t.c});
            const v1 = Vec3.new(@as(f32, @floatFromInt(TW * x)), @as(f32, @floatFromInt(TW * y)), 0);
            const v2 = Vec3.new(xo, yo, 0);
            try ctx.save();
            ctx.translate(v1.x(), v1.y(), 0);
            ctx.translate(v2.x(), v2.y(), 0);
            // ctx.scale(4, 4, 1);
            // const tc: [2:0]u8 = .{ 'R', 0 };
            // renderer.drawText(ctx, Vec3.new(0, 0, 0), tc[0..2]);

            var sprite_idx: u8 = 0;
            if (runner.anim) |a| {
                sprite_idx = a.getSequenceIndex();
            }

            const face: f32 = switch (runner.facing) {
                Action.LEFT => 1,
                Action.RIGHT => -1,
                else => 1,
            };
            const off: f32 = if (face < 0) TW else 0;
            renderer.drawImageRect(ctx, Vec3.new(off, 0, 0), Vec3.new(off + TW * face, TW, 0), ImageRect.fromImage(
                spritesheet,
                16,
                16,
                sprite_idx,
            ));
            ctx.restore();
        }

        ctx.restore();

        // text message
        switch (game_state.state) {
            GameState.WAIT, GameState.START_LEVEL, GameState.PLAYING_INTRO => {
                var tmp: [64]u8 = [_]u8{0} ** 64;
                const title = std.fmt.bufPrint(&tmp, "Level {}", .{game_state.level + 1}) catch {
                    return game.scene.SceneError.OutOfMemory;
                };
                renderer.drawText(
                    ctx,
                    Vec3.new(@as(f32, @floatFromInt(renderer.screen.width / 2)), @as(f32, @floatFromInt(renderer.screen.height / 3)) - 20, 0),
                    title,
                    0,
                );
            },
            GameState.WAIT_NEXT => {
                renderer.drawText(
                    ctx,
                    Vec3.new(@as(f32, @floatFromInt(renderer.screen.width / 2)), @as(f32, @floatFromInt(renderer.screen.height / 3)) - 20, 0),
                    "Level Complete",
                    0,
                );
            },
            GameState.PLAYING,
            GameState.PLAYING_DIED => {
                var tmp: [64]u8 = [_]u8{0} ** 64;
                const title = std.fmt.bufPrint(&tmp, "Lv.{} ${}/{}", .{
                    game_state.level + 1,
                    level.base_gold_count - level.gold_count,
                    level.base_gold_count,
                }) catch {
                    return;
                };
                renderer.drawText(ctx, Vec3.new(2, 2, 0), title, 1);
            },
            else => {},
        }
    }
}

fn cleanup(self: *Scene) void {
    cleanupLodeRunner();
    if (self.data) |data| {
        self.allocator.destroy(data);
    }
}
pub const SceneVTable: Scene.SceneVTable = .{
    .init = &init,
    .enter = &enter,
    .leave = &leave,
    .update = &update,
    .draw = @ptrCast(&draw),
    .cleanup = &cleanup,
};

pub fn createScene(allocator: Allocator) !*Scene {
    if (scene_created) {
        return scene_instance;
    }
    const sd: SceneData = .{};
    scene_instance = try Scene.init(allocator, @constCast(&sd), @ptrCast(&SceneVTable));
    scene_created = true;
    return scene_instance;
}
