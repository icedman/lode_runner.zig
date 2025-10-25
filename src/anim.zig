const std = @import("std");
const Allocator = std.mem.Allocator;
const ArrayList = std.ArrayList;

pub const AnimCallback = ?*const fn (*Anim) void;
const MAX_ANIMS = 16;

pub const Anim = struct {
    // frames
    active: bool = false,
    frame_count: u16 = 0,
    current_frame: u16 = 0,
   
    // interval
    length: u16 = 8,
    ticks: u16 = 0,
    speed: u16 = 1,

    loop: bool = false,

    on_animate: AnimCallback = null,
    on_complete: AnimCallback = null,

    data: ?*anyopaque = null,

    pub fn init(frame_count: u16, cb: AnimCallback) Anim {
        return Anim{
            .active = true,
            .frame_count = frame_count,
            .on_complete = cb,
        };
    }

    pub fn update(self: *Anim) void {
        if (!self.active) return;
        if (self.ticks >= self.length) {
            self.ticks -= self.length;
            self.current_frame += 1;
            if (self.on_animate) |cb| {
                cb(self);
            }
            if (self.current_frame >= self.frame_count) {
                if (self.on_complete) |cb| {
                    cb(self);
                }
                if (self.loop) {
                    self.current_frame = 0;
                } else {
                    self.active = false;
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
            if (!self.anims[idx].active) {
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
    
    pub fn clear(self: *Animations) void {
        for (0..self.anims.len) |idx| {
            self.anims[idx].active = false;
        }
    }
};
