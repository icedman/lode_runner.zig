const std = @import("std");
const za = @import("za");
const game = @import("game");
const lr = @import("lode_runner");
const Vec3 = za.Vec3;
const Context = game.context.Context;
const Image = game.image.Image;
const Sound = game.sound.Sound;
const Platform = game.platform.Platform;
const Scene = game.scene.BaseScene;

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
const physfs = jok.physfs;
const jok_window_size = jok.config.WindowSize{
    .custom = .{ .width = 800, .height = 600 },
};
const zaudio = jok.zaudio;

const Allocator = std.mem.Allocator;
var batchpool: j2d.BatchPool(64, false) = undefined;

var global_ctx: jok.Context = undefined;
var textures: [32]jok.Texture = undefined;
var texturesInfo: [32]jok.Texture.Info = undefined;
var texture_count: usize = 0;

var sounds: [32]*zaudio.Sound = undefined;
var sound_count: usize = 0;
var font: game.font.Font = .{};

var menuScene: *Scene = undefined;
var gameScene: *Scene = undefined;

fn makeNullTerminated(allocator: std.mem.Allocator, s: []const u8) ![:0]u8 {
    var buf = try allocator.alloc(u8, s.len + 1);
    @memcpy(buf[0..s.len], s);
    buf[s.len] = 0;
    return buf[0..s.len :0]; // returns a null-terminated slice
}

fn image_loader(platform: *Platform, path: []const u8) !Image {
    const allocator = platform.allocator;

    std.debug.print("loading image#{} {s}\n", .{ texture_count, path });
    const cstr = try makeNullTerminated(allocator, path);
    defer allocator.free(cstr);
    const tx = global_ctx.renderer().createTextureFromFile(allocator, cstr, .static, false) catch |err| {
        std.debug.print("unable to load image {any}\n", .{err});
        return Image{};
    };
    const info = try tx.query();
    const img = Image{
        .id = texture_count + 0x1000,
        .width = info.width,
        .height = info.height,
    };
    textures[texture_count] = tx;
    texturesInfo[texture_count] = info;
    texture_count += 1;
    return img;
}

fn sound_loader(platform: *Platform, path: []const u8) !Sound {
    const allocator = platform.allocator;

    std.debug.print("loading sound#{} {s}\n", .{ sound_count, path });
    const cstr = try makeNullTerminated(allocator, path);
    defer allocator.free(cstr);
    const sfx = global_ctx.audioEngine().createSoundFromFile(
        cstr,
        .{},
    ) catch {
        std.debug.print("error loading sound {s}\n", .{path});
        return Sound{};
    };
    const snd = Sound{
        .id = sound_count + 0x1000,
    };
    sounds[sound_count] = sfx;
    sound_count += 1;
    return snd;
}

var files: [32]std.fs.File = [_]std.fs.File{undefined} ** 32;
var files_count: usize = 0;

const File = game.file.File;
pub fn file_opener(platform: *Platform, path: []const u8, mode: u8) !File {
    if (files_count >= 32) files_count = 0;
    const f = std.fs.cwd().openFile(path, .{
        .mode = if (mode == 0) .read_only else .read_write,
    }) catch {
        return File{};
    };
    _ = platform;
    files[files_count] = f;
    files_count += 1;
    return File{
        .id = files_count - 1 + 0x1000,
        .mode = mode,
    };
}

pub fn file_reader(platform: *Platform, file: File, buffer: *std.ArrayList(u8)) !usize {
    if (file.id == 0) return 0;
    const f = files[file.id - 0x1000];

    var total_read: usize = 0;
    var buf: [1024]u8 = undefined;
    var reader = f.reader(&buf);

    var chunk: [512]u8 = undefined;
    while (true) {
        const bytes_read = reader.read(&chunk) catch {
            return 0;
        };
        if (bytes_read == 0) break; // EOF
        buffer.appendSlice(platform.allocator, chunk[0..bytes_read]) catch {
            break;
        };
        total_read += bytes_read;
    }
    return total_read;
}

pub fn file_writer(platform: *Platform, file: File, data: []const u8) !usize {
    if (file.id == 0 or file.mode == 0) return 0;
    const f = files[file.id - 0x1000];

    var total_written: usize = 0;
    var buf: [1024]u8 = undefined;
    var writer: std.fs.File.Writer = f.writer(&buf);
    while (total_written < data.len) {
        const bytes_written = writer.interface.write(data[total_written..]) catch {
            break;
        };
        if (bytes_written == 0) break; // shouldn't happen normally
        total_written += bytes_written;
    }
    writer.interface.flush() catch {
        return 0;
    };
    _ = platform;
    return total_written;
}

pub fn file_closer(platform: *Platform, file: File) void {
    if (file.id == 0) return;
    const f = files[file.id - 0x1000];
    f.close();
    _ = platform;
}

pub fn init(ctx: jok.Context) !void {
    const allocator = ctx.allocator();

    global_ctx = ctx;
    try physfs.mount("physfs", "", true);

    lr.randSeed(0);

    var file_path: ?[]const u8 = null;
    var args = std.process.args();
    var arg = args.next(); // skips the executable name
    while (arg != null) {
        arg = args.next();
        if (arg == null) break;
        file_path = arg;
    }

    var engine = try game.engine.init(allocator, jok_window_size.custom.width, jok_window_size.custom.height);
    engine.platform.image_loader = image_loader;
    engine.platform.sound_loader = sound_loader;
    engine.platform.file_opener = file_opener;
    engine.platform.file_reader = file_reader;
    engine.platform.file_writer = file_writer;
    engine.platform.file_closer = file_closer;

    // {
    //     const ff = try engine.platform.openFile("./test.txt", 0);
    //     defer engine.platform.closeFile(ff);
    //
    //     var buf = try std.ArrayList(u8).initCapacity(allocator, 64);
    //     defer buf.deinit(allocator);
    //
    //     const sz = try engine.platform.readFile(ff, &buf);
    //     std.debug.print("{s} {}\n", .{buf.items, sz});
    // }
    // {
    //     const ff = try engine.platform.openFile("./test_write.txt", 1);
    //     defer engine.platform.closeFile(ff);
    //
    //     const sz = try engine.platform.writeFile(ff, "hello world");
    //     std.debug.print("{}\n", .{sz});
    // }

    {
        const scene = try lr.createGameScene(allocator, 0, 0);
        gameScene = @ptrCast(@alignCast(scene));
    }
    {
        const scene = try lr.createMenuScene(allocator);
        menuScene = @ptrCast(@alignCast(scene));
    }
    engine.setScene(@ptrCast(menuScene));

    const fontImage = engine.platform.loadImage("assets/fonts/font.png") catch {
        return error.OutOfMemory;
    };
    font = try game.font.Font.init(allocator, fontImage, 16, 16);
    engine.context.setFont(font);

    try engine.input_state.defineAction("dig_right", game.input.Button.INPUT_KEY_S);
    try engine.input_state.defineAction("dig_left", game.input.Button.INPUT_KEY_A);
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

    if (engine.input_state.wasButtonPressed(game.input.Button.INPUT_KEY_Q)) {
        engine.setScene(@ptrCast(menuScene));
    }

    for (0..engine.sound.playlist.items.len) |idx| {
        var snd = &engine.sound.playlist.items[idx];
        if (snd.id == 0) continue;
        const sfx = sounds[snd.id - 0x1000];
        // std.debug.print("{} {}\n", .{snd.id - 0x1000, snd.request});
        switch (snd.request) {
            Sound.PLAY => {
                if (!sfx.isPlaying()) {
                    sfx.setLooping(snd.loop);
                    sfx.setVolume(1.0);
                    try sfx.start();
                }
            },
            Sound.STOP => {
                if (sfx.isPlaying()) {
                    try sfx.seekToPcmFrame(0);
                    try sfx.stop();
                }
            },
            else => {},
        }
        snd.request = 0; // PURGE
    }

    try engine.update(ctx.deltaSeconds());

    engine.input_state.resetState();
}

pub fn draw(ctx: jok.Context) !void {
    const engine = game.engine.instance();
    // try ctx.renderer().clear(.{.r=255,.g=0,.b=255});
    try ctx.renderer().clear(.none);

    try engine.context.save();

    var b = try batchpool.new(.{});
    defer b.submit();

    try engine.draw();

    const renderer = &engine.renderer;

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
            .image => {
                try ctx.renderer().drawTexture(
                    textures[cmd.image.id - 0x1000],
                    .{
                        .x = 0,
                        .y = 0,
                        .width = @as(f32, @floatFromInt(cmd.image.width)),
                        .height = @as(f32, @floatFromInt(cmd.image.height)),
                    },
                    .{
                        .x = cmd.points[0].x(),
                        .y = cmd.points[0].y(),
                        .width = cmd.points[1].x() - cmd.points[0].x(),
                        .height = cmd.points[1].y() - cmd.points[0].y(),
                    },
                );
            },
            .imageRect => {
                try ctx.renderer().drawTexture(
                    textures[cmd.image.id - 0x1000],
                    .{
                        .x = cmd.points[2].x(),
                        .y = cmd.points[2].y(),
                        .width = cmd.points[3].x(),
                        .height = cmd.points[3].y(),
                    },
                    .{
                        .x = cmd.points[0].x(),
                        .y = cmd.points[0].y(),
                        .width = cmd.points[1].x() - cmd.points[0].x(),
                        .height = cmd.points[1].y() - cmd.points[0].y(),
                    },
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
    for (0..texture_count) |idx| {
        textures[idx].destroy();
    }
    for (0..sound_count) |idx| {
        sounds[idx].destroy();
    }
    menuScene.deinit();
    gameScene.deinit();
    game.engine.cleanup();
}
