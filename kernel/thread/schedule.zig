const std = @import("std");
const kernel = @import("kernel");
const gpa = kernel.gpa;
const Mutex = kernel.sync.Mutex;
const Thread = kernel.Thread;

/// Only one cpu may switch threadess at a time
var lock: Mutex = .{};

var next_idx: usize = 0;
var thread_list: std.ArrayList(*Thread) = .empty;

pub fn switchThread() void {
    lock.aquire();

    const current_thread = Thread.current();
    const cpu = current_thread.cpu.swap(null, .monotonic);

    while (true) {
        const thread = thread_list.items[next_idx];

        next_idx = (next_idx+1) % thread_list.items.len;

        if (thread.cpu.cmpxchgStrong(null, cpu, .monotonic, .monotonic) == null) {
            Thread.makeCurrent(thread);
            break;
        }
    }

    lock.release();

    Thread.arch.returnFromTrap();
}

pub fn addThread(thread: *Thread) !void {
    lock.aquire();
    defer lock.release();

    try thread_list.append(gpa, thread);
}
