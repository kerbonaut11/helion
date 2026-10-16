const std = @import("std");
const kernel = @import("kernel");
const gpa = kernel.gpa;
const trap = kernel.trap;
const debug = kernel.debug;
const device_tree = kernel.device_tree;
const Mutex = kernel.sync.Mutex;
const Thread = kernel.Thread;

/// Only one cpu may switch threadess at a time
var lock: Mutex = .{};

var next_idx: usize = 0;
var thread_list: @import("helion").HandleList(*Thread, Thread.Id)  = .empty;

pub fn init() !void {
    const cpus = device_tree.root.getChild("cpus").?;
    tick_freq = cpus.getProperty(u64, "timebase-frequency").?;
}

/// Returns next thread the scheduler wants to run
/// Consider current if not null
pub fn getNextThread(current: ?*Thread) *Thread {
    lock.aquire();
    defer lock.release();

    var lowest_balance: i64 = if (current) |t| t.time_balance else std.math.maxInt(i64);
    var lowest_balanced_thread  = current;

    for (thread_list.inner.items) |entry| {
        const thread = entry orelse continue;

        if (!thread.pinForSwitch(.ready)) continue;

        if (thread.getTimeBalance() >= lowest_balance) {
            debug.assert(thread.changeState(.pinned, .ready));
            continue;
        }

        if (lowest_balanced_thread != null and lowest_balanced_thread != current) {
            debug.assert(lowest_balanced_thread.?.changeState(.pinned, .ready));
        }

        lowest_balanced_thread = thread;
        lowest_balance = thread.getTimeBalance();
    }

    if (lowest_balanced_thread) |t| return t;

    @panic("todo handle no threads");
}

pub fn addThread(thread: *Thread) !Thread.Id {
    lock.aquire();
    defer lock.release();

    return try thread_list.alloc(thread, gpa);
}

pub fn threadById(id: Thread.Id) !*Thread {
    lock.aquire();
    defer lock.release();

    return thread_list.get(id) orelse return error.ThreadNotFound;
}

pub fn timerInterrupt() noreturn {
    const current = Thread.current();

    current.time_balance += timeToBalance(getTime() - current.active_time_stamp);
    current.active_time_stamp = getTime();

    const next = Thread.schedule.getNextThread(current);

    setTimer();

    if (next == current) {
        trap.@"return"();
    } else {
        std.log.debug("switching to {f}", .{next.id});
        next.switchTo(.ready);
    }
}

fn setTimer() void {
    switch (kernel.arch) {
        .riscv => {
            kernel.riscv.sbi.setTimer(tick_freq / interrupt_freq + getTicks());
        }
    }
}

/// speed of ticks in Hz
pub var tick_freq: u64 = undefined;
/// speed of timer interrupts in Hz
const interrupt_freq = 10;

/// Time in nanoseconds
pub const TimeVal = u64;

/// Get time for scheduling
pub fn getTime() TimeVal {
    const ns_per_tick: TimeVal = std.time.ns_per_s / tick_freq;

    return getTicks() * ns_per_tick;
}

pub fn getTicks() u64 {
    return switch (kernel.arch) {
        .riscv => kernel.riscv.csr.read(.time),
    };
}

pub fn timeToBalance(time: TimeVal) i64 {
    // TODO scale factor
    return @intCast(time);
}

pub fn updateSwitchTime(old: *Thread, new: *Thread) void {
    const current_time = getTime();
    old.time_balance += timeToBalance(current_time - old.active_time_stamp);
    new.time_balance -= timeToBalance(current_time - new.active_time_stamp);
}

/// Get time balance with last switch time of inactive thread
pub fn getTimeBalance(thread: *Thread) i64 {
    const current_time = getTime();
    return thread.time_balance - timeToBalance(current_time - thread.active_time_stamp);
}
