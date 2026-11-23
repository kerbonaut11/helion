const std = @import("std");
const kernel = @import("kernel");
const mem = kernel.mem;
const Thread = kernel.Thread;
const paging = kernel.mem.paging;
const VirtAddr = kernel.mem.VirtAddr;

pub const irq = @import("trap/irq.zig");
pub const riscv = @import("trap/riscv.zig");

const arch = switch (kernel.arch) {
    .riscv => riscv,
};

/// State of processor after trap
/// Has getter/setter for pc, stack pointer and return
pub const Regs = arch.Regs;
pub const init = arch.init;
pub const @"return" = arch.ret;

pub const interruptEnabled = arch.interruptEnabled;
pub const waitForInterrupt = arch.waitForInterrupt;

pub const PageFaultCause = enum {
    read,
    write,
    execute,

    fn validFor(cause: PageFaultCause, flags: paging.Flags) bool {
        return switch (cause) {
            .read => flags.read,
            .write => flags.write,
            .execute => flags.execute,
        };
    }
};

pub fn interruptEnable(on: bool) bool {
    const prev = interruptEnabled();
    arch.interruptEnable(on);
    return prev;
}

/// Page fault while in kernel mode
pub fn handleKernelPageFault(regs: *Regs, addr: VirtAddr, cause: PageFaultCause) noreturn {
    if (!mem.isKernelAddr(addr)) {
        tryHandlePageFault(addr, cause) catch {
            regs.setPc(mem.symbolAddr("userMemcpyEnd"));
            regs.setReturn(1); // return error
        };

        @"return"(regs);
    }
    
    std.debug.panicExtra(regs.getPc(), "kernel fault accessing {x}", .{addr});
}

pub fn handlePageFault(addr: VirtAddr, cause: PageFaultCause) void {
    tryHandlePageFault(addr, cause) catch @panic("todo: real fault");
}

/// Tries to handle fault because of missing page
/// returns error.InvalidUserPtr
pub fn tryHandlePageFault(addr: VirtAddr, cause: PageFaultCause) !void {
    const page_addr = mem.alignToPage(addr);
    const thread = Thread.current();
    const addr_space = thread.addr_space.?;

    addr_space.lock.aquire();
    defer addr_space.lock.release();

    const area = addr_space.areas.find(addr) orelse return error.InvalidUserPtr;
    if (area.backing == .free or !cause.validFor(area.flags)) return error.InvalidUserPtr;

    try area.populatePage(addr_space, page_addr);
}
