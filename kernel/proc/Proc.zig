//! Represents a user space thread

const std = @import("std");
const kernel = @import("kernel");
const gpa = kernel.gpa;
const AddrSpace = kernel.mem.AddrSpace;
const PhysAddr = kernel.mem.PhysAddr;
const VirtAddr = kernel.mem.VirtAddr;
const debug = kernel.debug;
const paging = kernel.mem.paging;
const mem = kernel.mem;
const riscv = kernel.riscv;
const Cpu = kernel.Cpu;
const Atomic = kernel.sync.Atomic;
const Files = @import("Files.zig");
const Proc = @This();

pub const arch = switch (kernel.arch) {
    .riscv => @import("riscv.zig"),
};

pub const schedule = @import("schedule.zig");

/// Register values at last trap
/// Has pc: VirtAddr field containing source address of trap
regs: arch.Regs,

addr_space: *AddrSpace,

/// Start of the kernel stack
/// Used as stack pointer after interrupts
kernel_stack_top: VirtAddr,

/// Open fds
files: *Files,

/// Set by trap-handler when accessing invalid user memory 
user_memory_fault: bool = false,

/// CPU the process runs on
cpu: Atomic(?*Cpu) = .init(null),

/// Create new process
/// if 'addr_space' is null create a new 'AddrSpace'
pub fn init(addr_space: ?*AddrSpace) !*Proc {
    const alloc = try gpa.create(Proc);
    alloc.* = .{
        .addr_space = if (addr_space) |x| x.addRef() else try AddrSpace.init(),
        .kernel_stack_top = try mem.allocKernelStack(),
        .regs = .init(),
        .files = try .init(try kernel.dtb.DeviceFile.init(.{.read = true}), kernel.fs.log.get(), undefined),
    };
    return alloc;
}

pub fn run(proc: *Proc) noreturn {
    proc.makeCurrent();

    arch.returnFromTrap();
}

/// Header of init executable.
/// Segments are page aligned and right after each other in the file and memory
/// so only sizes are needed.
pub const InitHeader = extern struct {
    /// Start of mapping in virtual memory
    pub const base_addr: VirtAddr = 0x10000; 

    pub const magic_val: u32 = @bitCast(@as([4]u8, "init".*));

    magic: u32 = magic_val,

    text_size: usize,
    ro_data_size: usize,
    data_size: usize,
    bss_size: usize,

    entry: VirtAddr,
};

/// Map init executable to memory
pub fn mapInit(proc: *Proc) !void {
    proc.makeCurrent();

    var paddr = mem.init_paddr orelse return error.InitNotFound;

    const header = mem.physToPtr(*const InitHeader, paddr);
    if (header.magic != InitHeader.magic_val) return error.BadInitExecutable;

    var vaddr = InitHeader.base_addr;

    const load_segements = [_]struct{usize, paging.Flags} {
        .{header.text_size,    .{.user = true, .execute = true, .write = false}},
        .{header.ro_data_size, .{.user = true, .write = false}},
        .{header.data_size,    .{.user = true}},
    };

    for (load_segements) |seg| {
        const unaligned_size, const flags = seg;
        const size = mem.alignUp(unaligned_size, mem.page_size);
        try proc.addr_space.mmapFixed(vaddr, size, .{.fixed_addr = paddr}, flags);
        paddr += size;
        vaddr += size;
    }

    const bss_size = mem.alignUp(header.bss_size, mem.page_size);
    try proc.addr_space.mmapFixed(vaddr, bss_size, .alloc, .{.user = true, .write = true});

    @memset(@as([*]u8, @ptrFromInt(vaddr))[0..bss_size], 0);

    proc.regs.pc = header.entry;
}

pub fn makeCurrent(proc: *Proc) void {
    proc.addr_space.makeCurrent();

    switch (kernel.arch) {
        .riscv => {
            asm volatile ("mv tp, %[proc]" :: [proc] "r" (proc));
            riscv.csr.write(.sscratch, @intFromPtr(proc));
        }
    }
}

pub fn current() *Proc {
    return switch (kernel.arch) {
        .riscv => asm("" : [tp] "={tp}" (->*Proc)),
    };
}
