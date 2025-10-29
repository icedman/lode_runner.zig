const std = @import("std");
const types = @import("types.zig");
const Allocator = std.mem.Allocator;
const ArrayList = std.ArrayList;

pub const AnimCallback = ?*const fn (*Anim) void;
const MAX_ANIMS = 32;

pub const Anim = struct {
    // frames
    active: bool = false,
    frame_count: u8 = 0,
    current_frame: u8 = 0,

    sequence: []const u8 = "",

    // interval
    length: u8 = (16 / types.scaleDown),
    ticks: u8 = 0,
    speed: u8 = 2,

    ticks_seconds: f32 = 0,
    in_seconds: bool = false,

    loop: bool = false,
    stopped: bool = false,

    on_animate: AnimCallback = null,
    on_complete: AnimCallback = null,

    data: ?*anyopaque = null,

    pub const STOP: u8 = 255;

    pub fn init(frame_count: u8, cb: AnimCallback) Anim {
        return Anim{
            .active = true,
            .frame_count = frame_count,
            .on_complete = cb,
        };
    }

    pub fn inSeconds(self: *Anim) void {
        self.speed = 0;
        self.in_seconds = true;
    }

    pub fn update(self: *Anim, delta: f32) void {
        if (!self.active) return;

        if (self.in_seconds) {
            self.ticks_seconds += delta;
            if (self.ticks_seconds > 1.0) {
                self.ticks = self.length;
                self.ticks_seconds -= 1.0;
                // std.debug.print("{}/{}\n", .{self.current_frame, self.frame_count});
            }
        }

        if (self.ticks >= self.length) {
            self.ticks -= self.length;
            self.ticks_seconds = @floatFromInt(self.ticks); 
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

        if (!self.stopped) {
            self.ticks += self.speed;
            self.ticks_seconds += delta;
        }
    }

    pub fn stop(self: *Anim) void {
        self.stopped = true;
        if (self.on_complete) |cb| {
            cb(self);
        }
    }

    pub fn play(self: *Anim) void {
        self.stopped = false;
    }

    pub fn clear(self: *Anim) void {
        self.active = false;
        self.data = null;
        self.sequence = "";
    }

    pub fn setSequence(self: *Anim, sequence: []const u8) void {
        self.sequence = sequence;
        self.current_frame = 0;
        self.ticks = 0;
        self.ticks_seconds = 0;
    }

    pub fn getSequenceIndex(self: *Anim) u8 {
        if (self.sequence.len == 0) return 0;
        const f: f32 = @floatFromInt(self.current_frame);
        const l: f32 = @floatFromInt(self.frame_count);
        const s: f32 = @as(f32, @floatFromInt(self.sequence.len)) * f / l;
        const si: usize = @intFromFloat(s);
        const idx = self.sequence[si];
        if (idx == Anim.STOP) {
            self.stop();
        }
        return idx;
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

    pub fn addAnimation(self: *Animations, frame_count: u8, cb: AnimCallback) ?*Anim {
        for (0..self.anims.len) |idx| {
            if (!self.anims[idx].active) {
                self.anims[idx] = Anim.init(frame_count, cb);
                return &self.anims[idx];
            }
        }
        return null;
    }

    pub fn update(self: *Animations, delta: f32) void {
        var active: usize = 0;
        for (0..self.anims.len) |idx| {
            if (!self.anims[idx].active) continue;
            self.anims[idx].update(delta);
            active += 1;
        }
        // std.debug.print("{}\n", .{active});
    }

    pub fn clear(self: *Animations) void {
        for (0..self.anims.len) |idx| {
            self.anims[idx].clear();
        }
    }
};
