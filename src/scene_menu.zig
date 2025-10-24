const std = @import("std");
const game = @import("game");

const Context = game.context.ContextStack;

const Allocator = std.mem.Allocator;
const ArrayList = std.ArrayList;

const SceneData = struct {
    id: usize = 0,
    path: []const u8 = "",
    level: u16 = 0,
};

pub const Scene = game.scene.Scene(SceneData);

fn init(self: *Scene) !void {
    const data = try self.allocator.create(SceneData);
    if (self.data) |d| {
        data.* = d.*;
    }

    self.data = data;
}

fn enter(self: *Scene) game.scene.SceneError!void {
    _ = self;
}

fn update(self: *Scene, delta: f32) !void {
    _ = self;
    _ = delta;
}

fn draw(self: *Scene, ctx: *Context) game.scene.SceneError!void {
    ctx.setColor(.{ .r = 255, .g = 255, .b = 255 });
    if (self.data) |data| {
        _ = data;
    }
}

fn cleanup(self: *Scene) void {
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

pub fn createScene(allocator: Allocator, path: []const u8, level: u16) !*Scene {
    const sd: SceneData = .{ .path = path, .level = level };
    return try Scene.init(allocator, @constCast(&sd), @ptrCast(&SceneVTable));
}
