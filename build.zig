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
pub fn build(b: *Build) !void {
    const config = Config{
        .arch = .riscv64,
        .optimize = .Debug,
    };

    const libhelion = b.addModule("helion", .{
        .root_source_file = b.path("lib/root.zig"),
    });
    libhelion.addImport("helion", libhelion);

    const kernel = buildKernel(b, config);
    const init = buildInit(b, config);
    const drivers = .{
        buildDriver(b, config, "tmpfs", "drivers/fs/tmp/main.zig"),
        buildDriver(b, config, "virtio_blk", "drivers/blk/virtio/main.zig"),
    };
    const image = makeImage(b, kernel, init, &drivers);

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
    module.addImport("helion", b.modules.get("helion").?);

    const elf = b.addExecutable(.{
        .name = "kernel",
        .root_module = module,
        .use_lld = true,
        .use_llvm = true,
        .linkage = .static,
    });
    elf.setLinkerScript(b.path("kernel/linker.ld"));
    b.installArtifact(elf);

    b.installDirectory(.{
        .source_dir = elf.getEmittedDocs(),
        .install_dir = .prefix,
        .install_subdir = "docs",
    });

    const bin = b.addObjCopy(elf.getEmittedBin(), .{.format = .bin});

    return bin.getOutput();
}

fn buildInit(b: *Build, config: Config) Build.LazyPath {
    const elf = b.addExecutable(.{
        .name = "init",
        .root_module = b.addModule("init", .{
            .target = config.getTarget(b),
            .optimize = config.optimize,
            .root_source_file = b.path("init/main.zig"),
        })
    });

    elf.setLinkerScript(b.path("init/linker.ld"));
    elf.root_module.addImport("helion", b.modules.get("helion").?);
    b.installArtifact(elf);

    const bin = b.addObjCopy(elf.getEmittedBin(), .{.format = .bin});

    return bin.getOutput();
}

pub fn makeImage(b: *Build, kernel: Build.LazyPath, init: Build.LazyPath, drivers: []const Driver) Build.LazyPath {
    const cmd = b.addRunArtifact(buildTool(b, "mkimg", "mkimg.zig"));

    cmd.addArg("-k");
    cmd.addFileArg(kernel);

    cmd.addArg("-f");
    cmd.addPrefixedFileArg("init=", init);

    for (drivers) |driver| {
        const prefix = std.fmt.allocPrint(b.allocator, "{s}=", .{driver.name}) catch unreachable;
        cmd.addArg("-f");
        cmd.addPrefixedFileArg(prefix, driver.bin);
    }

    cmd.addArg("-o");
    const out = cmd.addOutputFileArg("Image");

    return out;
}

const Driver = struct {
    name: []const u8,
    bin: Build.LazyPath,
};

fn buildDriver(b: *Build, config: Config, name: []const u8, root: []const u8) Driver {
    const exe = b.addExecutable(.{
        .name = name,
        .root_module = b.addModule(name, .{
            .target = config.getTarget(b),
            .optimize = config.optimize,
            .root_source_file = b.path(root),
        })
    });
    
    exe.root_module.addImport("helion", b.modules.get("helion").?);
    exe.setLinkerScript(b.path("init/linker.ld"));
    b.installArtifact(exe);

    return .{
        .name = name,
        .bin = exe.getEmittedBin(),
    };
}

fn runStep(b: *Build, config: Config, image: Build.LazyPath) void {
    const cmd = b.addSystemCommand(switch (config.arch) {
        .riscv64 => &.{"qemu-system-riscv64", "-M", "virt"},
        else => unreachable,
    });

    cmd.addArg("-drive");
    cmd.addPrefixedFileArg("if=none,readonly=true,id=d0,file=", image);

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
