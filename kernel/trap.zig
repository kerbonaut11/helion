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

pub const init = arch.init;
pub const @"return" = arch.ret;

pub const interruptEnabled = arch.interruptEnabled;
pub const waitForInterrupt = arch.waitForInterrupt;

const PageFaultCause = enum {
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

pub fn handlePageFault(unaligned_addr: VirtAddr, cause: PageFaultCause) void {
    std.log.debug("fault {} at {x}", .{cause, unaligned_addr});

    const addr = mem.alignToPage(unaligned_addr);
    const thread = Thread.current();
    const addr_space = thread.addr_space.?;

    addr_space.lock.aquire();
    defer addr_space.lock.release();

    const area = addr_space.areas.find(addr) orelse return handleRealFault(addr, cause);
    if (area.backing == .free or !cause.validFor(area.flags)) return handleRealFault(addr, cause);

    area.populatePage(addr_space, addr) catch |err| {
        std.log.debug("fault load: {}", .{err});
        return handleRealFault(addr, cause);
    };
}

/// Page fault is not evicted page or cow but segfault
fn handleRealFault(addr: VirtAddr, cause: PageFaultCause) void {
    std.debug.panic("handle fault at {x} {}", .{addr, cause});
}
