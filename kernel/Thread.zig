const std = @import("std");
const helion = std.os.helion;
const kernel = @import("kernel");
const gpa = kernel.gpa;
const AddrSpace = kernel.mem.AddrSpace;
const PhysAddr = kernel.mem.PhysAddr;
const VirtAddr = kernel.mem.VirtAddr;
const debug = kernel.debug;
const paging = kernel.mem.paging;
const mem = kernel.mem;
const trap = kernel.trap;
const irq = kernel.trap.irq;
const riscv = kernel.riscv;
const Cpu = kernel.Cpu;
const Mutex = kernel.sync.Mutex;
const Elf = kernel.Elf;
const File = kernel.fs.File;
const Node = kernel.Node;
const Handle = kernel.Handle;
const Atomic = kernel.sync.Atomic;
const Thread = @This();

pub const arch = switch (kernel.arch) {
    .riscv => @import("Thread/riscv.zig"),
};

pub const schedule = @import("Thread/schedule.zig");
pub const start = @import("Thread/start.zig");

pub const UserArgs = start.UserArgs;

pub const WaitState = enum(u32) {
    ready,
    suspended,
};

pub const Regs = arch.Regs;

pub const Id = helion.ThreadId;

pub const StartCtx = union(enum) {
    user: UserArgs,
    irq_handler: irq.HandlerStartCtx,
    init,
};

id: Id,

/// Can only run in kernel mode
kernel_worker: bool = false,

addr_space: *AddrSpace,

handles: *Handle.List,

/// Start of the kernel stack
/// Used as stack pointer after interrupts
kernel_stack_top: VirtAddr,

/// Set by trap-handler when accessing invalid user memory 
user_memory_fault: bool = false,

/// Protects 'cpu' and 'wait_state'
switch_lock: Mutex = .{},

/// CPU the threadess runs on
cpu: ?*Cpu = null,

/// Only valid when not running
wait_state: WaitState,

/// Value used by scheduler to select next thread to run 
/// Increased when thread is running and decreased when inactive
/// Doesnt not take last time since active into acount
time_balance: i64 = 0,
/// Time when the thread became active/inactive
active_time_stamp: schedule.TimeVal,

/// Registers saved during context switch
regs: Regs,

start_ctx: StartCtx,

pub const byId = schedule.threadById;

pub const InitOptions = struct {
    kernel_worker: bool,
    wait_state: WaitState = .ready,
    start_ctx: StartCtx,
    addr_space: ?*AddrSpace = null,
    handles: ?*Handle.List = null,
};

pub fn init(options: InitOptions) !*Thread {
    const thread = try gpa.create(Thread);

    debug.assert(!options.kernel_worker or options.addr_space == null);

    const addr_space = if (options.kernel_worker)
        AddrSpace.getKernel()
    else if (options.addr_space) |addr_space|
        addr_space.addRef()
    else 
        try AddrSpace.init();

    const handles = if (options.kernel_worker)
        Handle.List.getKernel()
    else if (options.handles) |handles|
        handles.addRef()
    else 
        try Handle.List.init();

    const stack_top = try mem.allocKernelStack();

    const func = switch (options.start_ctx) {
        .user => &start.userStart,
        .irq_handler => &irq.handlerStart,
        .init => undefined,
    };

    thread.* = .{
        .kernel_worker = options.kernel_worker,
        .id = try schedule.addThread(thread),
        .wait_state = options.wait_state,
        .active_time_stamp = schedule.getTime(),
        .cpu = null,

        .addr_space = addr_space,
        .handles = handles,

        .kernel_stack_top = stack_top,
        .regs = .init(stack_top, func),

        .start_ctx = options.start_ctx,
    };

    return thread;
}

pub fn initInitThread() !*Thread {
    const thread = try Thread.init(.{
        .kernel_worker = false,
        .start_ctx = .init,
    });

    thread.cpu = Cpu.current();
    Cpu.current().thread = thread;
    thread.addr_space.makeCurrent();

    return thread;
}

pub fn getInitExecutable() !*File {
    return Node.byPath("system/init").?.resource.file;
}

pub inline fn current() *Thread {
    return Cpu.current().thread.?;
}

pub fn setState(thread: *Thread, new: WaitState) void {
    thread.switch_lock.aquire();
    thread.wait_state = new;
    thread.switch_lock.release();
} 


/// Make thread new current thread and run it
/// 'switch_lock' must be held
/// Set state of current thread to 'exit_state'
pub fn switchTo(new: *Thread) void {
    const old = Thread.current();
    debug.assert(new != old);
    old.switch_lock.aquire();

    new.cpu = old.cpu;
    old.cpu = null;

    new.addr_space.makeCurrent();
    Cpu.current().thread = new;

    schedule.updateSwitchTime(old, new);

    new.wait_state = .ready;

    old.switch_lock.release();
    new.switch_lock.release();

    arch.contextSwitch(old, new);
}

pub const getTimeBalance = schedule.getTimeBalance;
