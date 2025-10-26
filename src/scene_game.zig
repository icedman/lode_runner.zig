const std = @import("std");
pub const game = @import("game");
pub const za = @import("za");

pub const types = @import("types.zig");
pub const lvl = @import("level.zig");
pub const grd = @import("guard.zig");
pub const runnr = @import("runner.zig");
pub const scene_game = @import("scene_game.zig");
pub const anim = @import("anim.zig");

pub const Level = lvl.Level;
pub const Runner = runnr.Runner;
pub const Guard = grd.Guard;
pub const Enemies = grd.Enemies;
pub const Animations = anim.Animations;
pub const Action = types.Action;
pub const Tile = types.Tile;
pub const State = types.Tile;
pub const getHoleAt = runnr.getHoleAt;
pub const getGuardAt = grd.getGuardAt;

pub const randInt = types.randInt;

pub const Image = game.image.Image;
pub const ImageRect = game.image.ImageRect;
pub const SceneError = game.scene.SceneError;

var level: *Level = undefined;
var enemies: *Enemies = undefined;
var runner: *Runner = undefined;
var anims: *Animations = undefined;

const Context = game.context.ContextStack;

const Vec3 = za.Vec3;
const Allocator = std.mem.Allocator;
const ArrayList = std.ArrayList;

const WIN_WAIT_FRAMES = 12;

const SceneData = struct {
    id: usize = 0,
    path: []const u8 = "",
    level: u16 = 0,
};

pub const Scene = game.scene.Scene(SceneData);
var tileset: Image = undefined;
var spritesheet: Image = undefined;

fn initLodeRunner(allocator: Allocator) !void {
    anims = try Animations.init(allocator);
    enemies = try Enemies.init(allocator);
    runner = try Runner.init(allocator);
    level = try Level.init(allocator, "", 1);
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

    const data = try allocator.create(SceneData);
    if (self.data) |d| {
        data.* = d.*;
    }

    const engine = game.engine.instance();
    tileset = engine.platform.loadImage("tileset.png") catch {
        return SceneError.OutOfMemory;
    };
    spritesheet = engine.platform.loadImage("characters.png") catch {
        return SceneError.OutOfMemory;
    };

    self.data = data;
}

fn enter(self: *Scene) game.scene.SceneError!void {
    _ = self;
}

fn update(self: *Scene, delta: f32) !void {
    const engine = game.engine.instance();

    _ = self;
    _ = delta;

    var input: i16 = runner.lastLeftRight; //  Action.UNKNOWN;
    runner.lastLeftRight = Action.UNKNOWN;
    if (engine.input_state.isActionDown("left")) {
        input = Action.LEFT;
        runner.lastLeftRight = Action.LEFT;
    }
    if (engine.input_state.isActionDown("right")) {
        input = Action.RIGHT;
        runner.lastLeftRight = Action.RIGHT;
    }
    if (engine.input_state.isActionDown("dig_left")) {
        input = Action.DIG_LEFT;
    }
    if (engine.input_state.isActionDown("dig_right")) {
        input = Action.DIG_RIGHT;
    }
    if (engine.input_state.isActionDown("up")) {
        input = Action.UP;
    }
    if (engine.input_state.isActionDown("down")) {
        input = Action.DOWN;
    }

    anims.update();

    if (runner.action == Action.DEAD) {
        // we're dead.. wait for respawn
        return;
    }

    {
        // win?
        const lv = Level.instance();
        const gold_complete = lv.gold_count == 0;
        // if (gold_complete) {
        //     runner.action = Action.DEAD;
        //     const ans = anim.Animations.instance();
        //     _ = ans.addAnimation(WIN_WAIT_FRAMES, winAnimComplete);
        //     return;
        // }
        if (gold_complete and runner.pos.y == 0 and runner.pos.yOffset == 0) {
            runner.action = Action.DEAD;
            const ans = anim.Animations.instance();
            _ = ans.addAnimation(WIN_WAIT_FRAMES, winAnimComplete);
            return;
        }
    }

    runnr.moveRunner(input);
    grd.moveGuard();
}

fn winAnimComplete(self: *anim.Anim) void {
    _ = self;
    const lv = Level.instance();
    _ = lv.loadNext() catch {};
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

    if (self.data) |data| {
        _ = data;

        try ctx.save();
        ctx.setColor(.{ .r = 255, .g = 255, .b = 255 });
        const TW = types.tileWidth; // : u16 = (renderer.screen.width / 28);

        // ctx.scale(2, 2, 0);
        // ctx.translate(TW * 1.5, TW * 1.5, 0);

        // draw map
        for (0..level.height) |y| {
            for (0..level.width) |x| {
                const t = level.tiles[x][y];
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
            const xo = gpos.xOffset;
            const yo = gpos.yOffset;
            const v1 = Vec3.new(@as(f32, @floatFromInt(TW * x)), @as(f32, @floatFromInt(TW * y)), 0);
            const v2 = Vec3.new(@as(f32, @floatFromInt(xo)), @as(f32, @floatFromInt(yo)), 0);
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
            const xo = runner.pos.xOffset;
            const yo = runner.pos.yOffset;
            // const t = level.tiles[x][y];
            // std.debug.print("{c}\n", .{t.c});
            const v1 = Vec3.new(@as(f32, @floatFromInt(TW * x)), @as(f32, @floatFromInt(TW * y)), 0);
            const v2 = Vec3.new(@as(f32, @floatFromInt(xo)), @as(f32, @floatFromInt(yo)), 0);
            // const tc: [2:0]u8 = .{ 'R', 0 };
            try ctx.save();
            ctx.translate(v1.x(), v1.y(), 0);
            ctx.translate(v2.x(), v2.y(), 0);
            // ctx.scale(4, 4, 1);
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
    .update = &update,
    .draw = @ptrCast(&draw),
    .cleanup = &cleanup,
};

pub fn createScene(allocator: Allocator, path: []const u8, index: u16) !*Scene {
    const sd: SceneData = .{ .path = path, .level = index };
    return try Scene.init(allocator, @constCast(&sd), @ptrCast(&SceneVTable));
}
