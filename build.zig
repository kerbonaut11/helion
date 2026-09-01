const std = @import("std");
const Build = std.Build;
const Target = std.Target;

const Config = struct {
    arch: std.Target.Cpu.Arch,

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
    };

    const usrlib = b.addModule("usrlib", .{
        .root_source_file = b.path("usrlib/root.zig"),
    });

    const kernel_module = b.addModule("kernel", .{
        .root_source_file = b.path("kernel/root.zig"),
        .target = config.getTarget(b),
        .pic = true,
    });
    kernel_module.addImport("kernel", kernel_module);
    kernel_module.addImport("usrlib", usrlib);

    const kernel = b.addExecutable(.{
        .name = "kernel",
        .root_module = kernel_module,
        .use_lld = true,
        .use_llvm = true,
        .linkage = .static,
    });
    kernel.setLinkerScript(b.path("kernel.ld"));
    b.installArtifact(kernel);

    b.installDirectory(.{
        .source_dir = kernel.getEmittedDocs(),
        .install_dir = .prefix,
        .install_subdir = "docs",
    });

    const kernel_bin = b.addObjCopy(kernel.getEmittedBin(), .{.format = .bin});

    const init_elf = b.addExecutable(.{
        .name = "init.elf",
        .root_module = b.addModule("init", .{
            .target = config.getTarget(b),
            .root_source_file = b.path("init/main.zig"),
        })
    });
    init_elf.setLinkerScript(b.path("init/init.ld"));
    init_elf.root_module.addImport("kernel", kernel_module);
    init_elf.root_module.addImport("usrlib", usrlib);
    b.installArtifact(init_elf);

    const init_bin = b.addObjCopy(init_elf.getEmittedBin(), .{.format = .bin});

    const mkimg = buildTool(b, "mkimg", "mkimg.zig");
    const mkimg_cmd = b.addRunArtifact(mkimg);
    mkimg_cmd.addArg("-k");
    mkimg_cmd.addFileArg(kernel_bin.getOutput());

    mkimg_cmd.addArg("-f");
    mkimg_cmd.addPrefixedFileArg("init=", init_bin.getOutput());

    mkimg_cmd.addArg("-o");
    const image = mkimg_cmd.addOutputFileArg("Image");

    const install_image = b.addInstallFile(image, "Image");
    b.getInstallStep().dependOn(&install_image.step);

    const run = b.addSystemCommand(switch (config.arch) {
        .riscv64 => &.{"qemu-system-riscv64", "-M", "virt", "-kernel"},
        else => unreachable,
    });

    run.addFileArg(image);

    if (b.option(bool, "debug", "") orelse false) {
        run.addArgs(&.{"-s", "-S"});
    }

    b.step("run", "run with QEMU").dependOn(&run.step);
}
