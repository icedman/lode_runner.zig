const std = @import("std");
const Allocator = std.mem.Allocator;
const ArrayList = std.ArrayList;

pub const AnimCallback = ?*const fn (*Anim) void;
const MAX_ANIMS = 16;

pub const Anim = struct {
    frames: u16 = 0,
    index: u16 = 0,

    length: u16 = 8,
    ticks: u16 = 0,
    speed: u16 = 1,

    loop: bool = false,

    on_animate: AnimCallback = null,
    on_complete: AnimCallback = null,

    data: ?*anyopaque = null,

    pub fn init(frames: u16, cb: AnimCallback) Anim {
        return Anim{
            .frames = frames,
            .on_complete = cb,
        };
    }

    pub fn update(self: *Anim) void {
        if (self.frames == 0) return;
        if (self.ticks >= self.length) {
            self.ticks -= self.length;
            self.index += 1;
            if (self.on_animate) |cb| {
                cb(self);
            }
            if (self.index >= self.frames) {
                if (self.on_complete) |cb| {
                    cb(self);
                }
                if (self.loop) {
                    self.index = 0;
                } else {
                    self.frames = 0;
                }
            }
        }
        self.ticks += self.speed;
    }

    pub fn setData(self: *Anim, data: *anyopaque) void {
        self.data = data;
    }
};

var animations_instance: *Animations = undefined;

pub const Animations = struct {
    allocator: Allocator,
    anims: [MAX_ANIMS]Anim = [_]Anim{Anim{}} ** MAX_ANIMS,

    pub fn init(allocator: Allocator) !*Animations {
        const animations = try allocator.create(Animations);
        animations_instance = animations;
        animations.* = .{
            .allocator = allocator,
        };
        return animations;
    }

    pub fn deinit(self: *Animations) void {
        self.allocator.destroy(self);
    }

    pub fn instance() *Animations {
        return animations_instance;
    }

    pub fn addAnimation(self: *Animations, frames: u16, cb: AnimCallback) ?*Anim {
        for (0..self.anims.len) |idx| {
            if (self.anims[idx].frames == 0) {
                self.anims[idx] = Anim.init(frames, cb);
                return &self.anims[idx];
            }
        }
        return null;
    }

    pub fn update(self: *Animations) void {
        for (0..self.anims.len) |idx| {
            self.anims[idx].update();
        }
    }
};
