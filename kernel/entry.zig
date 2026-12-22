const std = @import("std");
const kernel = @import("kernel");
const mem = kernel.mem;
const trap = kernel.trap;
const debug = kernel.debug;
const device_tree = kernel.device_tree;
const Cpu = kernel.Cpu;
const BlockDevice = kernel.BlockDevice;
const Stream = kernel.Stream;
const Thread = kernel.Thread;
const Node = kernel.Node;

const stack_size = 2*1024*1024; // 2Mib
export const init_stack align(32) linksection(".init_stack") = std.mem.zeroes([stack_size]u8);

// Entry point for the kernel
// Runs twice if the kernel starts in low memory
export fn _start() linksection(".text.start") callconv(.naked) void {
    switch (kernel.arch) {
        .riscv => {
            asm volatile (
                \\ lla t0, dtb_addr
                \\ sd a1, (t0)
                \\ lla sp, init_stack_end
                \\ j switchToHHM
                :: [stack_size] "i" (stack_size)
            );
        },
    }
}

export fn switchToHHM() noreturn {
    mem.initKernelMemory();

    const hhm_offset = mem.kernel_start_abs - mem.symbolAddr("kernel_start");
    const root_table = mem.paging.getInitRootTable();

    switch (kernel.arch) {
        .riscv => {
            // identy map physical memory
            for (root_table.entries[0..root_table.entries.len/2], 0..) |*entry, i| {
                entry.* = .init(i*(mem.huge_page_size*512*512), .{.execute = true});
            }

            root_table.makeRoot();

            asm volatile (
                \\ lla t0, hhmJump
                \\ add t0, t0, %[hhm_offset]
                \\ jr t0
                \\hhmJump:
                \\ lla sp, init_stack_end
                \\ j main
                :: [hhm_offset] "{t1}" (hhm_offset)
            );
        }
    }

    unreachable;
}

export fn main() noreturn {
    trap.init();
    debug.initEarlyWriter();

    tryInit() catch |err| {
        std.debug.panic("failed to initialise: {}", .{err});
        while (true) {}
    };
}

fn tryInit() !noreturn {
    try mem.paging.initRootEntries();
    try Cpu.init();

    try device_tree.parse();
    try device_tree.initMem();

    mem.Region.printInfo();
    try mem.page.allocator.init();
    try device_tree.initIrq();

    _ = try Thread.initInitThread();

    try Node.initTree();

    try device_tree.initDevices();

    try Thread.start.runUser(.{
        .file = try Thread.getInitExecutable(),
        .stdin = .{.stream = &Stream.log},
        .stdout = .{.stream = &Stream.log},
        .stderr = .{.stream = &Stream.log},
    });
}
