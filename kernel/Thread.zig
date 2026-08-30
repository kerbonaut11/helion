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
const riscv = kernel.riscv;
const Cpu = kernel.Cpu;
const Mutex = kernel.sync.Mutex;
const Atomic = kernel.sync.Atomic;
const Thread = @This();

pub const arch = switch (kernel.arch) {
    .riscv => @import("Thread/riscv.zig"),
};

pub const schedule = @import("Thread/schedule.zig");

pub const State = enum(u32) {
    /// Ready to run again
    ready,
    /// Runnig on cpu
    runnig,
    pinned,
    suspened,

    /// Waiting for send
    blocked_receiving,
    /// Transfer operation in progress
    receiving,

    /// Waiting for receive
    blocked_sending,
    /// Transfer operation in progress
    sending,

    waiting_for_reply,
};

pub const Regs = arch.Regs;

pub const Id = usrlib.ThreadId;

id: Id,

/// Register values at last trap
/// Has pc: VirtAddr field containing source address of trap
regs: arch.Regs,

addr_space: *AddrSpace,

/// Start of the kernel stack
/// Used as stack pointer after interrupts
kernel_stack_top: VirtAddr,

/// Set by trap-handler when accessing invalid user memory 
user_memory_fault: bool = false,

/// CPU the threadess runs on
cpu: ?*Cpu = null,

state: Atomic(State) = .init(.suspened),

state_data: union {
    _: void,

    blocked_sending: struct{is_call: bool},
    waiting_for_reply: struct{callee: *Thread},
} = .{._ = {}},

/// Threads that send to this
blocked_sending: kernel.Queue(*Thread) = .empty,
blocked_sending_lock: Mutex = .{},

/// Value used by scheduler to select next thread to run 
/// Increased when thread is running and decreased when inactive
/// Doesnt not take last time since active into acount
time_balance: i64 = 0,
/// Time when the thread became active/inactive
active_time_stamp: schedule.TimeVal,

/// Create new threadess
/// Creates new AddrSpace if null
pub fn init(inherited_addr_space: ?*AddrSpace) !*Thread {
    const thread = try gpa.create(Thread);

    const addr_space = if (inherited_addr_space) |x| x.addRef() else try AddrSpace.init();

    thread.* = .{
        .addr_space = addr_space,
        .kernel_stack_top = try mem.allocKernelStack(),
        .regs = .init(),
        .id = try schedule.addThread(thread),
        .state = .init(.ready),
        .active_time_stamp = schedule.getTime(),
    };

    return thread;
}

pub const byId = schedule.threadById;

pub fn runInitThread() !noreturn {
    const thread = try Thread.init(null);

    setCurrentPointer(thread);
    thread.addr_space.makeCurrent();

    try thread.mapInit();

    thread.cpu = try Cpu.init();
    thread.state.raw = .runnig;

    arch.returnFromTrap();
}

/// Map init executable to memory
fn mapInit(thread: *Thread) !void {
    const InitHeader = usrlib.InitHeader;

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

/// Atomic cas on state
/// Returns true and sets new state if state is equal to 'from'
pub fn changeState(thread: *Thread, from: State, to: State) bool {
    return thread.state.cmpxchgStrong(from, to, .monotonic, .monotonic) == null;
}

/// Make sure no other cpu tries to switch to this thread
/// Returns false if state is not equal to expected_state
pub fn pinForSwitch(thread: *Thread, expected_state: State) bool {
    return thread.changeState(expected_state, .pinned);
}

/// Must be pinned using pinForSwitch
/// Make thread new current thread and run it
/// Set state of current thread to 'new_state'
pub fn switchTo(new: *Thread, new_state: State) noreturn {
    const old = Thread.current();
    debug.assert(new != old);

    new.cpu = old.cpu;
    old.cpu = null;

    debug.assertEq(new.state.swap(.runnig, .monotonic), .pinned);

    new.addr_space.makeCurrent();
    setCurrentPointer(new);

    schedule.updateSwitchTime(old, new);

    debug.assertEq(old.state.swap(new_state, .monotonic), .runnig);

    arch.returnFromTrap();
}

fn setCurrentPointer(thread: *Thread) void {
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

/// Run other pinned thread 
/// When the scheduler runs this thread again, the function returns
/// Set state of current thread to 'new_state'
pub const switchInSyscall = arch.switchInSyscall;

pub const getTimeBalance = schedule.getTimeBalance;
