const std = @import("std");
const game = @import("game");
const scene_game = @import("scene_game.zig");
const za = @import("za");
const Context = game.context.ContextStack;
const Vec3 = za.Vec3;
const lvl = @import("level.zig");
const state = @import("state.zig");
const types = @import("types.zig");
const menu = @import("menu.zig");

const MenuItem = menu.MenuItem;
const Menu = menu.Menu;
const Tile = types.Tile;

const Allocator = std.mem.Allocator;
const ArrayList = std.ArrayList;

const Image = game.image.Image;
const ImageRect = game.image.ImageRect;
var tileset: Image = undefined;
var sheets_loaded: bool = false;

const Sound = game.sound.Sound;
var mainMenu: Menu = Menu{};
var selectPackMenu: Menu = Menu{};
var selectLevelMenu: Menu = Menu{};
var currentMenu: ?*Menu = &mainMenu;

var mainMenuSfx: Sound = .{};
var sounds_loaded = false;

const SceneData = struct {
    id: usize = 0,
    preview: ?*lvl.Level = null,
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

    if (!sheets_loaded) {
        tileset = engine.platform.loadImage("assets/images/tileset.png") catch {
            return;
        };
        sheets_loaded = true;
    }

    mainMenu.items[0] = MenuItem{
        .id = MenuCommand.PLAY_NOW,
        .title = "Play now",
    };
    mainMenu.items[1] = MenuItem{
        .id = MenuCommand.SELECT_PACK,
        .title = "Select Level",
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
        selectPackMenu.item_count = idx; //  + 1; (exclude scenes)
    }

    selectLevelMenu.parent = &selectPackMenu;
    selectLevelMenu.items[0] = MenuItem{
        .id = MenuCommand.PLAY_NOW,
    };

    self.data = data;
}

fn setStartBackground(self: *Scene) !void {
    if (self.data) |data| {
        if (data.preview) |pr| {
            pr.deinit();
        }
        data.preview = lvl.Level.initPreview(self.allocator, 5, 1) catch {
            return;
        };
    }
}

fn setPreview(self: *Scene) !void {
    if (self.data) |data| {
        if (data.preview) |pr| {
            pr.deinit();
        }
        data.preview = lvl.Level.initPreview(
            self.allocator,
            @intCast(selectPackMenu.selected_idx),
            @intCast(selectLevelMenu.selected_idx),
        ) catch {
            return;
        };
    }
}

fn enter(self: *Scene) game.scene.SceneError!void {
    game.engine.instance().sound.play(mainMenuSfx, true);
    selectPackMenu.selected_idx = state.GameState.instance().pack;
    selectLevelMenu.selected_idx = state.GameState.instance().level;
    currentMenu = &mainMenu;
    try setStartBackground(self);
    state.GameState.instance().scene = state.GameState.SCENE_MENU;
}

fn leave(self: *Scene) void {
    _ = self;
    game.engine.instance().sound.stop(mainMenuSfx);
}

fn update(self: *Scene, delta: f32) !void {
    _ = delta;

    const engine = game.engine.instance();
    if (currentMenu) |mnu| {
        var update_preview = false;
        if (engine.input.wasActionPressed("up") or engine.input.isActionDown("left")) {
            if (mnu.selected_idx > 0) {
                mnu.selected_idx -= 1;
                update_preview = currentMenu == &selectLevelMenu;
            }
        }
        if (engine.input.wasActionPressed("down") or engine.input.isActionDown("right")) {
            if (mnu.selected_idx + 1 < mnu.item_count) {
                mnu.selected_idx += 1;
                update_preview = currentMenu == &selectLevelMenu;
            }
        }

        if (mnu.selected_idx >= mnu.item_count) {
            mnu.selected_idx = mnu.item_count;
        }

        if (update_preview) {
            try setPreview(self);
        }

        // activate
        if (engine.input.wasActionPressed("dig_right")) {
            const currentItem = mnu.items[mnu.selected_idx];
            var action = currentItem.id;
            if (currentMenu == &selectLevelMenu) {
                action = MenuCommand.PLAY_NOW;
            }
            switch (action) {
                MenuCommand.PLAY_NOW => {
                    state.GameState.instance().pack = @intCast(selectPackMenu.selected_idx);
                    state.GameState.instance().level = @intCast(selectLevelMenu.selected_idx);
                    const scene = try scene_game.createScene(self.allocator);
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
                    try setPreview(self);
                },
                else => {},
            }
        }

        // back
        if (engine.input.wasActionPressed("dig_left")) {
            if (mnu.parent) |pm| {
                currentMenu = pm;
                if (currentMenu != &selectLevelMenu) {
                    try setStartBackground(self);
                }
            }
        }
    }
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

fn drawPreview(self: *Scene) !void {
    const engine = game.engine.instance();
    const renderer = &engine.renderer;
    var ctx = &engine.context;

    if (self.data.?.preview) |level| {
        // camera
        const virtual_width: f32 = 400;
        const virtual_height: f32 = 240;
        const virtual_x: f32 = @as(f32, @floatFromInt(renderer.screen.width)) / 2 - virtual_width / 2;
        const virtual_y: f32 = @as(f32, @floatFromInt(renderer.screen.height)) / 2 - virtual_height / 2;

        const map_width: f32 = 16 * @as(f32, @floatFromInt(level.width));
        const map_height: f32 = 16 * @as(f32, @floatFromInt(level.height));

        const center_x: f32 = virtual_width / 2 - map_width / 2;
        const center_y: f32 = virtual_height / 2 - map_height / 2;
        const map_x = center_x;
        const map_y = center_y;

        // const diff_x: f32 = virtual_width - map_width;
        // const diff_y: f32 = virtual_height - map_height;
        // if (rpos.x < 28 / 3) {
        //     map_x -= diff_x / 2;
        // } else if (rpos.x > 28 - (28 / 3)) {
        //     map_x += diff_x / 2;
        // }
        // if (rpos.y < 16 / 3) {
        //     map_y -= diff_y / 2;
        // } else if (rpos.y > 16 - (16 / 3)) {
        //     map_y += diff_y / 2;
        // }

        const virtual_offset = Vec3.new(virtual_x, virtual_y, 0);
        const map_offset = Vec3.new(map_x, map_y, 0);
        const current_offset = virtual_offset.add(map_offset);

        const TW = 16;

        try ctx.save();
        ctx.translate(@floor(current_offset.x()), @floor(current_offset.y()), 0);

        // draw map
        for (0..level.height) |y| {
            for (0..level.width) |x| {
                var t = level.tiles[x][y];
                if (t.b == '0') {
                    t.base = Tile.GUARD;
                }
                if (t.b == '&') {
                    t.base = Tile.RUNNER;
                }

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

        ctx.restore();
    }
}

fn draw(self: *Scene, ctx: *Context) game.scene.SceneError!void {
    ctx.setColor(.{ .r = 255, .g = 255, .b = 255 });

    const engine = game.engine.instance();
    const renderer = &engine.renderer;

    var item_pos = Vec3.new(20, 20, 0);

    if (self.data) |data| {
        if (data.preview) |_| {
            try drawPreview(self);
        }
    }
    
    if (currentMenu == &mainMenu) {
        item_pos = item_pos.add(Vec3.new(0,40,0));
    }

    if (currentMenu == &selectLevelMenu) {
        var tmp: [64]u8 = [_]u8{0} ** 64;
        const title = std.fmt.bufPrint(&tmp, "Level {}/{}", .{
            selectLevelMenu.selected_idx + 1,
            lvl.level_files[selectPackMenu.selected_idx].levels,
        }) catch {
            return game.scene.SceneError.OutOfMemory;
        };

        renderer.drawText(ctx, item_pos, title, 1);
        const v1 = item_pos.add(Vec3.new(-4, -4, 0));
        const v2 = item_pos.add(Vec3.new(200, 20 - 4, 0));
        renderer.drawRectangle(ctx, v1, v2);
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
        if (data.preview) |lv| {
            lv.deinit();
            data.preview = null;
        }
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
