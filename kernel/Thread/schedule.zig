const std = @import("std");
const kernel = @import("kernel");
const gpa = kernel.gpa;
const debug = kernel.debug;
const Mutex = kernel.sync.Mutex;
const Thread = kernel.Thread;

/// Only one cpu may switch threadess at a time
var lock: Mutex = .{};

var next_idx: usize = 0;
var thread_list: kernel.HandleList(Thread, Thread.Id)  = .empty;

/// Returns next thread the scheduler wants to run
pub fn getNextThread() *Thread {
    lock.aquire();
    defer lock.release();

    var lowest_balance: i64 = std.math.maxInt(i64);
    var lowest_balanced_thread: ?*Thread = null;

    for (thread_list.inner.items) |entry| {
        const thread = entry orelse continue;

        if (!thread.pinForSwitch(.ready)) continue;

        if (thread.getTimeBalance() >= lowest_balance) {
            debug.assert(thread.changeState(.pinned, .ready));
            continue;
        }

        if (lowest_balanced_thread) |lowest| {
            debug.assert(lowest.changeState(.pinned, .ready));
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

    return try thread_list.alloc(thread);
}

pub fn threadById(id: Thread.Id) ?*Thread {
    lock.aquire();
    defer lock.release();

    return thread_list.get(id);
}

/// Time in nanoseconds
pub const TimeVal = u64;

/// Get time for scheduling
pub fn getTime() TimeVal {
    const freq: TimeVal = 0x989680;
    const ns_per_tick: TimeVal = std.time.ns_per_s / freq;

    return getTicks() * ns_per_tick;
}

pub fn getTicks() u64 {
    return switch (kernel.arch) {
        .riscv => asm ("rdtime %[out]" : [out] "=r" (->TimeVal)),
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
