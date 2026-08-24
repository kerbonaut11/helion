//! Represents a user space thread

const std = @import("std");
const usrlib = @import("usrlib");
const kernel = @import("kernel");
const gpa = kernel.gpa;
const AddrSpace = kernel.mem.AddrSpace;
const PhysAddr = kernel.mem.PhysAddr;
const VirtAddr = kernel.mem.VirtAddr;
const debug = kernel.debug;
const paging = kernel.mem.paging;
const mem = kernel.mem;
const fs = kernel.fs;
const riscv = kernel.riscv;
const Cpu = kernel.Cpu;
const Atomic = kernel.sync.Atomic;
const Files = @import("Files.zig");
const Thread = @This();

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

/// CPU the threadess runs on
cpu: Atomic(?*Cpu) = .init(null),

/// Create new threadess
/// Creates new AddrSpace or Files if null
pub fn init(inherited_addr_space: ?*AddrSpace, inherited_files: ?*Files) !*Thread {
    const thread = try gpa.create(Thread);

    const addr_space = if (inherited_addr_space) |x| x.addRef() else try AddrSpace.init();
    const files = if (inherited_files) |x| x.addRef() else try Files.init();

    thread.* = .{
        .addr_space = addr_space,
        .kernel_stack_top = try mem.allocKernelStack(),
        .regs = .init(),
        .files = files,
    };

    try schedule.addThread(thread);

    return thread;
}

pub fn run(thread: *Thread) noreturn {
    thread.makeCurrent();

    arch.returnFromTrap();
}

pub fn spawnInitThread() !*Thread {
    const thread = try Thread.init(null ,null);

    try thread.mapInit();

    thread.cpu.raw = try Cpu.init();

    const log_file = try fs.log.initFile(.{.write = true, .read = false});
    try thread.files.set(.stdout, log_file.addRef());
    try thread.files.set(.stderr, log_file);

    return thread;
}

/// Map init executable to memory
fn mapInit(thread: *Thread) !void {
    const InitHeader = usrlib.InitHeader;

    thread.makeCurrent();

    var paddr = mem.init_paddr orelse return error.InitNotFound;

    const header = mem.physToPtr(*const InitHeader, paddr);
    if (header.magic != InitHeader.magic_val) return error.BadInitExecutable;

    var vaddr = InitHeader.base_addr;

    const load_segements = [_]struct{usize, paging.Flags} {
        .{@intFromPtr(header.text_size),    .{.user = true, .execute = true, .write = false}},
        .{@intFromPtr(header.ro_data_size), .{.user = true, .write = false}},
        .{@intFromPtr(header.data_size),    .{.user = true}},
    };

    for (load_segements) |seg| {
        const unaligned_size, const flags = seg;
        const size = mem.alignUp(unaligned_size, mem.page_size);
        try thread.addr_space.mapTo(vaddr, paddr, size, flags);
        paddr += size;
        vaddr += size;
    }

    const bss_size = mem.alignUp(@intFromPtr(header.bss_size), mem.page_size);
    try thread.addr_space.map(vaddr, bss_size, .{.user = true, .write = true});

    @memset(@as([*]u8, @ptrFromInt(vaddr))[0..bss_size], 0);

    thread.regs.pc = @intFromPtr(header.entry);
}

pub fn makeCurrent(thread: *Thread) void {
    thread.addr_space.makeCurrent();

    switch (kernel.arch) {
        .riscv => {
            asm volatile ("mv tp, %[thread]" :: [thread] "r" (thread));
            riscv.csr.write(.sscratch, @intFromPtr(thread));
        }
    }
}

pub fn current() *Thread {
    return switch (kernel.arch) {
        .riscv => asm("" : [tp] "={tp}" (->*Thread)),
    };
}
