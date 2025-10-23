const std = @import("std");
const Allocator = std.mem.Allocator;
const ArrayList = std.ArrayList;

pub const AnimCallback = ?*const fn (*Anim) void;

pub const Anim = struct {
    frames: u16 = 0,
    index: u16 = 0,
    
    length: u16 = 0,
    ticks: u16 = 0,
    speed: u16 = 0,

    loop: bool = false,
    
    on_complete: AnimCallback = null,

    pub fn init(frames: u16, cb: AnimCallback) Anim {
        return Anim{
            .frames = frames,
            .on_complete = cb,
        };
    }

    pub fn update(self: *Anim) void {
        if (self.length == 0) return;
        self.ticks += self.speed;
        if (self.ticks >= self.length) {
            self.ticks -= self.length;
            self.index += 1;
            if (self.index >= self.frames) {
                if (self.on_complete) |f| {
                    f(self);
                }
                if (self.loop) {
                    self.index = 0;
                } else {
                    self.length = 0;
                }
            }
        }
    }
};

var animations_instance: *Animations  = undefined;

pub const Animations  = struct {
    allocator: Allocator,
    anims: [16]Anim = [_]Anim{Anim{}} ** 16,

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
};

