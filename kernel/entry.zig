const std = @import("std");
const kernel = @import("kernel");
const mem = kernel.mem;

const stack_size = 2*1024*1024; // 2Mib
export const init_stack align(32) linksection(".init_stack") = std.mem.zeroes([stack_size]u8);

// Entry point for the kernel
// Runs twice if the kernel starts in low memory
export fn _start() linksection(".text.start") callconv(.naked) void {
    switch (kernel.arch) {
        .riscv => {
            asm volatile (
                \\ lla sp, init_stack_end
                \\ j main
                :: [stack_size] "i" (stack_size)
            );
        },
    }
}

fn setupHHM() noreturn {
    mem.clearBSS();
    mem.paging.mapToHHM();

    const hhm_offset = mem.kernel_start_abs - mem.symbolAddr("kernel_start");
    const root_table = mem.paging.initRootTable();

    switch (kernel.arch) {
        .riscv => {
            // identy map physical memory
            for (root_table.entries[0..root_table.entries.len/2], 0..) |*entry, i| {
                entry.* = .init(i*(mem.huge_page_size*512*512), .{.execute = true});
            }

            root_table.makeRoot();

            asm volatile (
                \\ lla t0, _start
                \\ add t0, t0, %[hhm_offset]
                \\ jr t0
                :: [hhm_offset] "r" (hhm_offset)
            );
        }
    }

    unreachable;
}

export fn main() noreturn {
    if (@intFromPtr(&_start) < (1 << 63)) setupHHM();

    while (true) {}
}
