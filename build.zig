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

    b.installDirectory(.{
        .source_dir = kernel.getEmittedDocs(),
        .install_dir = .prefix,
        .install_subdir = "docs",
    });

    const image = b.addObjCopy(kernel.getEmittedBin(), .{.format = .bin});

    const install_kernel = b.addInstallBinFile(image.getOutput(), "Image");
    b.getInstallStep().dependOn(&install_kernel.step);
    b.installArtifact(kernel);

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

    const init = b.addObjCopy(init_elf.getEmittedBin(), .{.format = .bin});
    const install_init = b.addInstallBinFile(init.getOutput(), "init");
    b.getInstallStep().dependOn(&install_init.step);

    const run = b.addSystemCommand(switch (config.arch) {
        .riscv64 => &.{"qemu-system-riscv64", "-M", "virt", "-kernel"},
        else => unreachable,
    });

    run.addFileArg(image.getOutput());

    run.addArg("-initrd");
    run.addFileArg(init.getOutput());

    if (b.option(bool, "debug", "") orelse false) {
        run.addArgs(&.{"-s", "-S"});
    }

    b.step("run", "run with QEMU").dependOn(&run.step);
}
