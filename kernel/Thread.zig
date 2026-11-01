//! Represents a user space thread

const std = @import("std");
const helion = @import("helion");
const kernel = @import("kernel");
const gpa = kernel.gpa;
const AddrSpace = kernel.mem.AddrSpace;
const PhysAddr = kernel.mem.PhysAddr;
const VirtAddr = kernel.mem.VirtAddr;
const debug = kernel.debug;
const paging = kernel.mem.paging;
const mem = kernel.mem;
const trap = kernel.trap;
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
};

pub const Regs = arch.Regs;
pub const KernelRegs = arch.KernelRegs;

pub const Id = helion.Thread.Id;

id: Id,

/// Can only run in kernel mode
kernel_worker: bool = false,

/// Register values at last trap
/// Has pc: VirtAddr field containing source address of trap
regs: arch.Regs,

addr_space: ?*AddrSpace,

/// Start of the kernel stack
/// Used as stack pointer after interrupts
kernel_stack_top: VirtAddr,

/// Set by trap-handler when accessing invalid user memory 
user_memory_fault: bool = false,

/// CPU the threadess runs on
cpu: ?*Cpu = null,

state: Atomic(State) = .init(.suspened),

/// Value used by scheduler to select next thread to run 
/// Increased when thread is running and decreased when inactive
/// Doesnt not take last time since active into acount
time_balance: i64 = 0,
/// Time when the thread became active/inactive
active_time_stamp: schedule.TimeVal,

/// Registers saved during context switch
kernel_regs: KernelRegs,

pub const StartFunc = *const fn () callconv(.c) void;

pub const InitOptions = struct {
    kernel_worker: bool,
    state: State = .ready,
    addr_space: ?*AddrSpace = null,
    func: StartFunc,
};

pub fn init(options: InitOptions) !*Thread {
    const thread = try gpa.create(Thread);

    debug.assert(!options.kernel_worker or options.addr_space == null);

    const addr_space = if (options.addr_space) |as| 
        as.addRef() 
    else if (!options.kernel_worker)
        try AddrSpace.init()
    else null;

    const stack_top = try mem.allocKernelStack();

    thread.* = .{
        .kernel_worker = options.kernel_worker,
        .id = try schedule.addThread(thread),
        .state = .init(options.state),
        .active_time_stamp = schedule.getTime(),
        .cpu = null,

        .addr_space = addr_space,

        .kernel_stack_top = stack_top,
        .regs = .init(),
        .kernel_regs = .init(stack_top, options.func),
    };

    return thread;
}

pub fn initInitThread() !*Thread {
    const thread = try Thread.init(.{
        .kernel_worker = false,
        .state = .runnig,
        .func = undefined,
    });

    thread.cpu = Cpu.current();
    Cpu.current().thread = thread;
    thread.addr_space.?.makeCurrent();

    return thread;
}

pub const byId = schedule.threadById;

pub fn runInitThread() !noreturn {
    trap.@"return"();
}

pub fn current() *Thread {
    return Cpu.current().thread.?;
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
pub fn switchTo(new: *Thread, new_state: State) void {
    const old = Thread.current();
    debug.assert(new != old);

    new.cpu = old.cpu;
    old.cpu = null;

    debug.assertEq(new.state.swap(.runnig, .monotonic), .pinned);

    if (new.addr_space) |as| as.makeCurrent();
    Cpu.current().thread = new;

    schedule.updateSwitchTime(old, new);

    debug.assertEq(old.state.swap(new_state, .monotonic), .runnig);

    arch.contextSwitch(old, new);
}

pub const getTimeBalance = schedule.getTimeBalance;
