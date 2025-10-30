const std = @import("std");
const game = @import("game");
const scene_game = @import("scene_game.zig");
const za = @import("za");
const Context = game.context.ContextStack;
const Vec3 = za.Vec3;
const lvl = @import("level.zig");

const menu = @import("menu.zig");
const MenuItem = menu.MenuItem;
const Menu = menu.Menu;

const Allocator = std.mem.Allocator;
const ArrayList = std.ArrayList;

const Sound = game.sound.Sound;
var mainMenu: Menu = Menu{};
var selectPackMenu: Menu = Menu{};
var selectLevelMenu: Menu = Menu{};
var currentMenu: ?*Menu = &mainMenu;

var mainMenuSfx: Sound = .{};
var sounds_loaded = false;

const SceneData = struct {
    id: usize = 0,
};

pub const Scene = game.scene.Scene(SceneData);
var scene_instance: *Scene = undefined;
var scene_created = false;

const MenuCommand = struct {
    pub const PLAY_NOW = 0x10;
    pub const SELECT_PACK = 0x20;
    pub const SELECT_LEVEL = 0x21;
};

pub fn loadMenuSounds(engine: *game.engine.Engine) game.platform.PlatformError!void {
    if (sounds_loaded) return;
    sounds_loaded = true;
    mainMenuSfx = try engine.platform.loadSound("assets/sfx/mainmenu.mp3");
}

fn init(self: *Scene) !void {
    const data = try self.allocator.create(SceneData);
    if (self.data) |d| {
        data.* = d.*;
    }

    const engine = game.engine.instance();
    loadMenuSounds(engine) catch {};

    mainMenu.items[0] = MenuItem{
        .id = MenuCommand.PLAY_NOW,
        .title = "Play now",
    };
    mainMenu.items[1] = MenuItem{
        .id = MenuCommand.SELECT_PACK,
        .title = "Select Pack",
    };
    mainMenu.item_count = 2;
    mainMenu.selected_idx = 0;

    selectPackMenu.parent = &mainMenu;
    for (lvl.level_files, 0..) |lf, idx| {
        selectPackMenu.items[idx] = MenuItem{
            .id = MenuCommand.SELECT_LEVEL,
            .data = idx,
            .title = lf.title,
        };
        selectPackMenu.item_count = idx + 1;
    }

    selectLevelMenu.parent = &selectPackMenu;
    selectLevelMenu.items[0] = MenuItem{
        .id = MenuCommand.PLAY_NOW,
    };

    self.data = data;
}

fn enter(self: *Scene) game.scene.SceneError!void {
    _ = self;
    game.engine.instance().sound.play(mainMenuSfx, true);
}

fn leave(self: *Scene) void {
    _ = self;
    game.engine.instance().sound.stop(mainMenuSfx);
}

fn update(self: *Scene, delta: f32) !void {
    _ = delta;

    const engine = game.engine.instance();
    if (currentMenu) |mnu| {
        if (engine.input_state.wasActionPressed("up") or engine.input_state.isActionDown("left")) {
            if (mnu.selected_idx > 0) {
                mnu.selected_idx -= 1;
            }
        }
        if (engine.input_state.wasActionPressed("down") or engine.input_state.isActionDown("right")) {
            if (mnu.selected_idx + 1 < mnu.item_count) {
                mnu.selected_idx += 1;
            }
        }

        if (mnu.selected_idx >= mnu.item_count) {
            mnu.selected_idx = mnu.item_count;
        }

        // activate
        if (engine.input_state.wasActionPressed("dig_right")) {
            const currentItem = mnu.items[mnu.selected_idx];
            var action = currentItem.id;
            if (currentMenu == &selectLevelMenu) {
                action = MenuCommand.PLAY_NOW;
            }
            switch (action) {
                MenuCommand.PLAY_NOW => {
                    const scene = try scene_game.createScene(
                        self.allocator,
                        @intCast(selectPackMenu.selected_idx),
                        @intCast(selectLevelMenu.selected_idx),
                    );
                    engine.setScene(@ptrCast(scene));
                    return;
                },
                MenuCommand.SELECT_PACK => {
                    currentMenu = &selectPackMenu;
                },
                MenuCommand.SELECT_LEVEL => {
                    selectLevelMenu.selected_idx = 0;
                    selectLevelMenu.item_count = lvl.level_files[selectPackMenu.selected_idx].levels;
                    currentMenu = &selectLevelMenu;
                },
                else => {},
            }
        }

        // back
        if (engine.input_state.wasActionPressed("dig_left")) {
            if (mnu.parent) |pm| {
                currentMenu = pm;
            }
        }
    }
}

fn draw(self: *Scene, ctx: *Context) game.scene.SceneError!void {
    ctx.setColor(.{ .r = 255, .g = 255, .b = 255 });
    if (self.data) |data| {
        _ = data;
    }

    const engine = game.engine.instance();
    const renderer = &engine.renderer;

    var item_pos = Vec3.new(20, 20, 0);

    if (currentMenu == &selectLevelMenu) {
        var tmp: [32]u8 = [_]u8{0} ** 32;
        const title = std.fmt.bufPrint(&tmp, "Level {}", .{selectLevelMenu.selected_idx + 1}) catch {
            return game.scene.SceneError.OutOfMemory;
        };

        renderer.drawText(ctx, item_pos, title, 1);
        return;
    }

    if (currentMenu) |mnu| {
        for (0..mnu.item_count) |idx| {
            const menuItem = mnu.items[idx];
            if (menuItem.id == 0) break;

            if (idx == mnu.selected_idx) {
                const v1 = item_pos.add(Vec3.new(-4, -4, 0));
                const v2 = item_pos.add(Vec3.new(200, 20 - 4, 0));
                renderer.drawRectangle(ctx, v1, v2);
            }

            renderer.drawText(ctx, item_pos, menuItem.title, 1);
            item_pos = item_pos.add(Vec3.new(0, 24, 0));
        }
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
