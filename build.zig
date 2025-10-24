const std = @import("std");
const jok = @import("jok");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const dep_zalgebra = b.dependency("zalgebra", .{
        .target = target,
        .optimize = optimize,
    });
    const dep_game = b.dependency("game", .{
        .target = target,
        .optimize = optimize,
    });
    const mod = b.addModule("lode_runner", .{
        .root_source_file = b.path("src/lode_runner.zig"),
        .target = target,
        .imports = &.{
            .{
                .name = "za",
                .module = dep_zalgebra.module("zalgebra"),
            },
            .{
                .name = "game",
                .module = dep_game.module("game_zig"),
            },
        },
    });
    const exe = jok.createDesktopApp(
        b,
        "mygame",
        "src/main.zig",
        target,
        optimize,
        .{
            .additional_deps = &.{ .{
                .name = "za",
                .mod = dep_zalgebra.module("zalgebra"),
            }, .{
                .name = "game",
                .mod = dep_game.module("game_zig"),
            }, .{ .name = "lode_runner", .mod = mod } },
        },
    );
    const install_cmd = b.addInstallArtifact(exe, .{});
    b.getInstallStep().dependOn(&install_cmd.step);

    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(&install_cmd.step);

    if (b.args) |args| {
        run_cmd.addArgs(args);
    }

    const run_step = b.step("run", "Run game");
    run_step.dependOn(&run_cmd.step);
}
