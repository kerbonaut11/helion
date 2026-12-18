const std = @import("std");
const Build = std.Build;
const Target = std.Target;

const Config = struct {
    arch: std.Target.Cpu.Arch,
    optimize: std.builtin.OptimizeMode,

    pub fn getTarget(config: *const Config, b: *std.Build) std.Build.ResolvedTarget {
        const feature_sub = switch (config.arch) {
            .x86_64 => Target.x86.featureSet(&.{.sse, .mmx, .avx}),
            .riscv64 => Target.riscv.featureSet(&.{.f, .d, .q, .h}),
            else => unreachable,
        };

        const feature_add = switch (config.arch) {
            .x86_64 => Target.x86.featureSet(&.{.soft_float}),
            .riscv64 => Target.riscv.featureSet(&.{}),
            else => unreachable,
        };

        return b.resolveTargetQuery(.{
            .os_tag = .freestanding,
            .cpu_arch = config.arch,
            .cpu_model = .baseline,
            .cpu_features_add = feature_add,
            .cpu_features_sub  = feature_sub,
        });
    }
};

/// Build executable for host
fn buildTool(b: *Build, name: []const u8, path: []const u8) *Build.Step.Compile {
    const exe = b.addExecutable(.{
        .name = name,
        .root_module = b.addModule(name, .{
            .optimize = .Debug,
            .target = b.resolveTargetQuery(.{}),
            .root_source_file = b.path(path),
            .strip = false,
        })
    });

    b.installArtifact(exe);

    return exe;
}

var zig_helion: ?Build.LazyPath = null;

fn getZigHelion(b: *Build) Build.LazyPath {
    if (zig_helion) |x| return x;

    var cmd = b.addSystemCommand(&.{"sh"});
    cmd.addFileArg(b.path("build/build_zig.sh"));
    zig_helion = cmd.addOutputFileArg("zig_helion");
    cmd.addDirectoryArg2(b.path("zig/lib/"), .{});
    cmd.addDirectoryArg2(b.path("zig/src/"), .{});

    return zig_helion.?;
}

pub fn build(b: *Build) !void {
    const config = Config{
        .arch = .riscv64,
        .optimize = .Debug,
    };

    const kernel = buildKernel(b, config);
    const image = makeImage(b, kernel);

    b.getInstallStep().dependOn(&b.addInstallFile(image, "Image").step);

    runStep(b, config, image);
}

fn buildKernel(b: *Build, config: Config) Build.LazyPath {
    const module = b.addModule("kernel", .{
        .root_source_file = b.path("kernel/root.zig"),
        .target = config.getTarget(b),
        .pic = true,
        .optimize = config.optimize,
    });
    module.addImport("kernel", module);

    const elf = b.addExecutable(.{
        .name = "kernel",
        .root_module = module,
        .use_lld = true,
        .use_llvm = true,
        .linkage = .static,
        .zig_lib_dir = b.path("zig/lib"),
    });
    elf.setLinkerScript(b.path("kernel/linker.ld"));
    b.installArtifact(elf);

    const bin = b.addObjCopy(elf.getEmittedBin(), .{.format = .binary});

    return bin.getOutput();
}

fn makeImage(b: *Build, kernel: Build.LazyPath) Build.LazyPath {
    _ = b;
    return kernel;
}

fn buildInit(b: *Build, config: Config) Build.LazyPath {
    const module = b.addModule("init", .{
        .root_source_file = b.path("init/main.zig"),
        .target = config.getTarget(b),
        .optimize = config.optimize,
    });

    const elf = b.addExecutable(.{
        .name = "init",
        .root_module = module,
        .use_lld = true,
        .use_llvm = true,
        .linkage = .static,
        .zig_lib_dir = b.path("zig/lib"),
    });
    elf.setLinkerScript(b.path("init/linker.ld"));

    b.installArtifact(elf);

    return elf.getEmittedBin();
}

fn buildUserTest(b: *Build, config: Config) Build.LazyPath {
    const module = b.addModule("test", .{
        .root_source_file = b.path("init/test.zig"),
        .target = config.getTarget(b),
        .optimize = config.optimize,
    });

    const elf = b.addExecutable(.{
        .name = "init",
        .root_module = module,
        .use_lld = true,
        .use_llvm = true,
        .linkage = .static,
        .zig_lib_dir = b.path("zig/lib"),
    });
    elf.setLinkerScript(b.path("init/linker.ld"));

    b.installArtifact(elf);

    return elf.getEmittedBin();
}

fn buildFs(b: *Build, config: Config) Build.LazyPath {
    var mkfs = b.addSystemCommand(&.{"sh"});
    mkfs.addFileArg2(b.path("build/mkfs.sh"), .{});

    mkfs.addArg("-o");
    const result = mkfs.addOutputFileArg2("fs.tar", .{});

    mkfs.addArg("-f");
    mkfs.addFileArg2(buildInit(b, config), .{.prefix = "system/init="});

    mkfs.addArg("-f");
    mkfs.addFileArg2(buildUserTest(b, config), .{.prefix = "system/test="});

    return result;
}

fn runStep(b: *Build, config: Config, image: Build.LazyPath) void {
    const cmd = b.addSystemCommand(switch (config.arch) {
        .riscv64 => &.{"qemu-system-riscv64", "-M", "virt"},
        else => unreachable,
    });

    cmd.addArg("-drive");
    //cmd.addPrefixedFileArg("if=none,readonly=true,id=d0,file=", buildUserTest(b, config));
    cmd.addPrefixedFileArg("if=none,readonly=true,id=d0,file=", buildFs(b, config));

    cmd.addArgs(&.{"-device", "virtio-blk-device,drive=d0"});
    cmd.addArgs(&.{"-device", "virtio-gpu-device"});
    cmd.addArgs(&.{"-global", "virtio-mmio.force-legacy=false"});

    cmd.addArg("-kernel");
    cmd.addFileArg(image);

    if (b.option(bool, "debug", "") orelse false) {
        cmd.addArgs(&.{"-s", "-S"});
    }

    b.step("run", "run with QEMU").dependOn(&cmd.step);
}
