const std = @import("std");
const za = @import("za");
const game = @import("game");
const lr = @import("lode_runner");
const Vec3 = za.Vec3;
const Context = game.platform.Context;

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

pub fn init(ctx: jok.Context) !void {
    const level = try lr.Level.init(ctx.allocator(), "", 0);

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

    try engine.input_state.defineAction("forward", game.input.Button.INPUT_KEY_A);
    try engine.input_state.defineAction("brake", game.input.Button.INPUT_KEY_DOWN);
    try engine.input_state.defineAction("ebrake", game.input.Button.INPUT_KEY_B);
    try engine.input_state.defineAction("ebrake", game.input.Button.INPUT_KEY_S);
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

    for (engine.renderer.render_list.commands.items) |cmd| {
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
    game.engine.cleanup();
}
