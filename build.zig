//! zig build: the bookmark2 binary in zig-out/bin, linked against the
//! system's librec (GNU recutils). zig build test runs the tests.
const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    // where librec lives when it is not on the default search path
    const librec = b.option([]const u8, "librec-dir", "folder holding librec") orelse
        (if (target.result.os.tag == .macos) @as(?[]const u8, "/opt/homebrew/lib") else null);
    if (librec) |dir| mod.addLibraryPath(.{ .cwd_relative = dir });
    mod.linkSystemLibrary("rec", .{});
    const exe = b.addExecutable(.{ .name = "bookmark2", .root_module = mod });
    b.installArtifact(exe);

    const t = b.addSystemCommand(&.{ "bash", "test/cli_test.sh" });
    t.addArtifactArg(exe);
    // test also installs, so zig-out never lags a passing test
    const ts = b.step("test", "run the CLI tests on temp files");
    ts.dependOn(&t.step);
    ts.dependOn(b.getInstallStep());
}
