const std = @import("std");
const kernel = @import("kernel");
const mem = kernel.mem;
const debug = kernel.debug;
const dtb = kernel.dtb;
const Proc = kernel.Proc;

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
                \\ lla t0, main
                \\ add t0, t0, %[hhm_offset]
                \\ lla sp, init_stack_end
                \\ add sp, sp, %[hhm_offset]
                \\ jr t0
                :: [hhm_offset] "r" (hhm_offset)
            );
        }
    }

    unreachable;
}

export fn main() noreturn {
    Proc.arch.initInterrupts();
    debug.initEarlyWriter();

    tryInit() catch |err| {
        std.debug.panic("failed to initialise: {}", .{err});
        while (true) {}
    };
}

fn tryInit() !noreturn {
    try dtb.parse();
    try mem.paging.initRootEntries();
    try mem.heap.init();
    debug.testing.runTests();

    const init_proc = try Proc.init(null);
    init_proc.cpu.raw = try kernel.Cpu.init();
    try init_proc.mapInit();
    init_proc.run();

    unreachable;
}
