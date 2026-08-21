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
/// Creates new AddrSpace or Files if null
pub fn init(inherited_addr_space: ?*AddrSpace, inherited_files: ?*Files) !*Proc {
    const proc = try gpa.create(Proc);

    const addr_space = if (inherited_addr_space) |x| x.addRef() else try AddrSpace.init();
    const files = if (inherited_files) |x| x.addRef() else try Files.init();

    proc.* = .{
        .addr_space = addr_space,
        .kernel_stack_top = try mem.allocKernelStack(),
        .regs = .init(),
        .files = files,
    };

    try schedule.addProc(proc);

    return proc;
}

pub fn run(proc: *Proc) noreturn {
    proc.makeCurrent();

    arch.returnFromTrap();
}

pub fn spawnInitProc() !*Proc {
    const proc = try Proc.init(null ,null);

    try proc.mapInit();

    proc.cpu.raw = try Cpu.init();

    const log_file = try fs.log.initFile(.{.write = true, .read = false});
    try proc.files.set(.stdout, log_file.addRef());
    try proc.files.set(.stderr, log_file);

    return proc;
}

/// Map init executable to memory
fn mapInit(proc: *Proc) !void {
    const InitHeader = usrlib.InitHeader;

    proc.makeCurrent();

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
        try proc.addr_space.mmapFixed(vaddr, size, .{.fixed_addr = paddr}, flags);
        paddr += size;
        vaddr += size;
    }

    const bss_size = mem.alignUp(@intFromPtr(header.bss_size), mem.page_size);
    try proc.addr_space.mmapFixed(vaddr, bss_size, .alloc, .{.user = true, .write = true});

    @memset(@as([*]u8, @ptrFromInt(vaddr))[0..bss_size], 0);

    proc.regs.pc = @intFromPtr(header.entry);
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
