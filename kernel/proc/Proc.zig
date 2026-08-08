//! Represents a user space thread

const kernel = @import("kernel");
const gpa = kernel.gpa;
const AddrSpace = kernel.mem.AddrSpace;
const VirtAddr = kernel.mem.VirtAddr;
const Proc = @This();
const mem = kernel.mem;

pub const arch = switch (kernel.arch) {
    .riscv => @import("riscv.zig"),
};

/// Register values at last interrupt
regs: arch.Regs,

addr_space: *AddrSpace,

/// Start of the kernel stack
/// Used as stack pointer after interrupts
kernel_stack_top: VirtAddr,

/// Create new process
/// if 'addr_space' is null create a new 'AddrSpace'
pub fn init(addr_space: ?*AddrSpace) !*Proc {
    const alloc = try gpa.create(Proc);
    alloc.* = .{
        .addr_space = if (addr_space) |x| x.addRef() else try AddrSpace.init(),
        .kernel_stack_top = try mem.allocKernelStack(),
        .regs = .init()
    };
    return alloc;
}

pub fn run(proc: *Proc) noreturn {
    proc.makeCurrent();

    arch.returnFromInterrupt();
}

pub fn makeCurrent(proc: *Proc) void {
    proc.addr_space.makeCurrent();

    switch (kernel.arch) {
        .riscv => asm volatile ("mv tp, %[proc]" :: [proc] "r" (proc)),
    }
}

pub fn current() *Proc {
    return switch (kernel.arch) {
        .riscv => asm("" : [tp] "={tp}" (->*Proc)),
    };
}
