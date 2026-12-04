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
var thread_list: std.ArrayList(?*Thread)  = .empty;

/// Returns next thread the scheduler wants to run
/// May return current thread
pub fn tryGetNextThread() ?*Thread {
    const current = Thread.current();

    lock.aquire();
    defer lock.release();

    var lowest_balance: i64 = std.math.maxInt(i64);
    var lowest_balanced_thread: ?*Thread = null;

    for (thread_list.items) |entry| {
        const thread = entry orelse continue;

        thread.switch_lock.aquire();
        
        if ((thread.cpu != null and thread != current) or thread.wait_state == .suspended or thread.getTimeBalance() >= lowest_balance) {
            thread.switch_lock.release();
            continue;
        }

        if (lowest_balanced_thread) |lowest| {
            lowest.switch_lock.release();
        }

        lowest_balanced_thread = thread;
        lowest_balance = thread.getTimeBalance();
    }

    return lowest_balanced_thread;
}

pub fn getNextThread() *Thread {
    while (true) {
        if (tryGetNextThread()) |t| return t;
        std.log.debug("no active threads, waiting for interrupt", .{});
        trap.waitForInterrupt();
    }
}

pub fn yield() void {
    const current = Thread.current();
    const next = getNextThread();
    if (next == current) {
        current.switch_lock.release();
    } else {
        next.switchTo();
    }
}

pub fn addThread(thread: *Thread) !Thread.Id {
    lock.aquire();
    defer lock.release();

    try thread_list.append(gpa, thread);
    return @fromBackingInt(@intCast(thread_list.items.len-1));
}

pub fn threadById(id: Thread.Id) !*Thread {
    lock.aquire();
    defer lock.release();

    const idx = @backingInt(id);
    if (idx < 0 or idx > thread_list.items.len) return error.ThreadNotFound;
    return thread_list.items[@intCast(idx)] orelse return error.ThreadNotFound;
}

pub fn timerInterrupt() void {
    const current = Thread.current();

    current.time_balance += timeToBalance(getTime() - current.active_time_stamp);
    current.active_time_stamp = getTime();

    setTimer();

    yield();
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
