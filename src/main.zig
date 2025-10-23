const std = @import("std");
const za = @import("za");
const game = @import("game");
const lr = @import("lode_runner");
const Vec3 = za.Vec3;
const Context = game.platform.Context;

const Runner = lr.Runner;
const Level = lr.Level;
const Action = lr.Action;
const Tile = lr.Tile;
const Enemies = lr.Enemies;
const Animations = lr.Animations;

const jok = @import("jok");
const imgui = jok.imgui;
const j2d = jok.j2d;
const Color = jok.Color;
const jok_window_size = jok.config.WindowSize{
    .custom = .{ .width = 1280, .height = 720 },
};

var batchpool: j2d.BatchPool(64, false) = undefined;
var scale: f32 = 1.0;
var rotate: f32 = 0.0;
var translate: [2]f32 = .{ 0, 0 };

var level: *Level = undefined;
var enemies: *Enemies = undefined;
var runner: *Runner = undefined;
var anims: *Animations = undefined;

pub fn init(ctx: jok.Context) !void {
    const allocator = ctx.allocator();

    lr.randSeed(0);

    anims = try Animations.init(allocator);
    enemies = try Enemies.init(allocator);
    runner = try Runner.init(allocator);
    level = try Level.init(allocator, "", 0);

    std.debug.print("{any}\n", .{level.level});

    var file_path: ?[]const u8 = null;
    var args = std.process.args();
    var arg = args.next(); // skips the executable name
    while (arg != null) {
        arg = args.next();
        if (arg == null) break;
        file_path = arg;
    }

    var engine = try game.engine.init(ctx.allocator());
    // scene = try trackViewer.createScene(ctx.allocator(), file_path orelse track_name);
    // engine.setScene(@ptrCast(scene));

    try engine.input_state.defineAction("dig_right", game.input.Button.INPUT_KEY_A);
    try engine.input_state.defineAction("dig_left", game.input.Button.INPUT_KEY_B);
    try engine.input_state.defineAction("up", game.input.Button.INPUT_KEY_UP);
    try engine.input_state.defineAction("down", game.input.Button.INPUT_KEY_DOWN);
    try engine.input_state.defineAction("left", game.input.Button.INPUT_KEY_LEFT);
    try engine.input_state.defineAction("right", game.input.Button.INPUT_KEY_RIGHT);

    batchpool = try @TypeOf(batchpool).init(ctx);
}

pub fn event(ctx: jok.Context, e: jok.Event) !void {
    const engine = game.engine.instance();
    _ = ctx;
    switch (e) {
        .key_down, .key_up => |k| {
            const pressed = e == .key_down;
            // std.debug.print("{}\n", .{e});
            const ki = @intFromEnum(k.scancode);
            const kia = @intFromEnum(jok.io.Scancode.a);
            const kiz = @intFromEnum(jok.io.Scancode.z);
            if (ki >= kia and ki <= kiz) {
                const btn = @intFromEnum(game.input.Button.INPUT_KEY_A) + ki - kia;
                engine.input_state.setState(@enumFromInt(btn), pressed);
            }

            switch (k.scancode) {
                .left => engine.input_state.setState(game.input.Button.INPUT_KEY_LEFT, pressed),
                .right => engine.input_state.setState(game.input.Button.INPUT_KEY_RIGHT, pressed),
                .up => engine.input_state.setState(game.input.Button.INPUT_KEY_UP, pressed),
                .down => engine.input_state.setState(game.input.Button.INPUT_KEY_DOWN, pressed),
                else => {},
            }
        },
        else => {},
    }
}

pub fn update(ctx: jok.Context) !void {
    const engine = game.engine.instance();
    try engine.update(ctx.deltaSeconds() * 0.9);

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
    lr.runner.moveRunner(input);
    lr.guard.moveGuard();

    engine.input_state.resetState();
}

pub fn draw(ctx: jok.Context) !void {
    const engine = game.engine.instance();
    try ctx.renderer().clear(.none);

    // _ = ctx;
    try engine.context.save();

    var b = try batchpool.new(.{});
    defer b.submit();

    // b.translate(translate);
    // b.translate(.{ 1280 / 2, 800 / 2 });
    // b.scaleAroundWorldOrigin(.{ scale, scale });
    // b.rotateByLocalOrigin(rotate);

    try engine.draw();

    const cx = &engine.context;
    try cx.save();
    const TW = lr.types.tileWidth;
    cx.setColor(.{ .r = 255, .g = 255, .b = 255 });
    const renderer = &engine.renderer;

    cx.translate(TW * 1.5, TW * 1.5, 0);

    // draw map
    for (0..level.height) |y| {
        for (0..level.width) |x| {
            const t = level.tiles[x][y];
            if (t.base == Tile.EMPTY) continue;
            if (t.base == Tile.HLADR) continue;
            const v1 = Vec3.new(@as(f32, @floatFromInt(TW * x)), @as(f32, @floatFromInt(TW * y)), 0);
            // const v2 = Vec3.new(@as(f32, @floatFromInt(TW * (x + 1))), @as(f32, @floatFromInt(TW * (y + 1))), 0);
            const tc: [2:0]u8 = .{ t.c, 0 };
            try cx.save();
            cx.translate(v1.x(), v1.y(), 0);
            cx.scale(4, 4, 1);
            renderer.drawText(cx, Vec3.new(0, 0, 0), tc[0..2]);
            cx.restore();
            // renderer.drawRectangle(cx, v1, v2);
        }
    }

    // guards
    for (0..enemies.count) |idx| {
        const g = &enemies.guards[idx];
        if (g.action == lr.types.Action.REBORN) continue;
        const x = g.pos.x;
        const y = g.pos.y;
        const xo = g.pos.xOffset;
        const yo = g.pos.yOffset;
        const v1 = Vec3.new(@as(f32, @floatFromInt(TW * x)), @as(f32, @floatFromInt(TW * y)), 0);
        const v2 = Vec3.new(@as(f32, @floatFromInt(xo)), @as(f32, @floatFromInt(yo)), 0);
        const tc: [2:0]u8 = if (g.hasGold > 0) .{ 'V', 0 } else .{ 'G', 0 };
        try cx.save();
        cx.translate(v1.x(), v1.y(), 0);
        cx.translate(v2.x(), v2.y(), 0);
        cx.scale(4, 4, 1);
        renderer.drawText(cx, Vec3.new(0, 0, 0), tc[0..2]);
        cx.restore();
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
        const tc: [2:0]u8 = .{ 'R', 0 };
        try cx.save();
        cx.translate(v1.x(), v1.y(), 0);
        cx.translate(v2.x(), v2.y(), 0);
        cx.scale(4, 4, 1);
        renderer.drawText(cx, Vec3.new(0, 0, 0), tc[0..2]);
        cx.restore();
    }
    cx.restore();

    for (renderer.render_list.commands.items) |cmd| {
        // std.debug.print("l {any} - {any}\n", .{cmd.type, cmd.color});
        switch (cmd.type) {
            .text => {},
            .triangle => {
                try b.triangleFilled(
                    .{
                        .p0 = .{ .x = cmd.points[0].x(), .y = cmd.points[0].y() },
                        .p1 = .{ .x = cmd.points[1].x(), .y = cmd.points[1].y() },
                        .p2 = .{ .x = cmd.points[2].x(), .y = cmd.points[2].y() },
                    },
                    .{ .r = cmd.color.r, .g = cmd.color.g, .b = cmd.color.b },
                    .{},
                );
            },
            else => {
                try b.line(
                    .{ .x = cmd.points[0].x(), .y = cmd.points[0].y() },
                    .{ .x = cmd.points[1].x(), .y = cmd.points[1].y() },
                    .{ .r = cmd.color.r, .g = cmd.color.g, .b = cmd.color.b },
                    .{},
                );
            },
        }
    }
}

pub fn quit(ctx: jok.Context) void {
    _ = ctx;

    batchpool.deinit();
    level.deinit();
    runner.deinit();
    enemies.deinit();
    anims.deinit();
    game.engine.cleanup();
}
