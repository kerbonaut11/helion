const std = @import("std");
const kernel = @import("kernel");
const gpa = kernel.gpa;
const Mutex = kernel.sync.Mutex;
const Thread = kernel.Thread;

/// Only one cpu may switch threadess at a time
var lock: Mutex = .{};

var next_idx: usize = 0;
var thread_list: kernel.HandleList(Thread, Thread.Id)  = .empty;

pub fn switchThread() void {
    lock.aquire();

    std.log.debug("todo implement scheduler", .{});

    lock.release();

    Thread.arch.returnFromTrap();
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
