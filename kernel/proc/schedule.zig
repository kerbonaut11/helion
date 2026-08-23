const std = @import("std");
const kernel = @import("kernel");
const gpa = kernel.gpa;
const Mutex = kernel.sync.Mutex;
const Proc = kernel.Proc;

/// Only one cpu may switch process at a time
var lock: Mutex = .{};

var next_idx: usize = 0;
var proc_list: std.ArrayList(*Proc) = .empty;

pub fn switchProc() void {
    lock.aquire();

    const current_proc = Proc.current();
    const cpu = current_proc.cpu.swap(null, .monotonic);

    while (true) {
        const proc = proc_list.items[next_idx];

        next_idx = (next_idx+1) % proc_list.items.len;

        if (proc.cpu.cmpxchgStrong(null, cpu, .monotonic, .monotonic) == null) {
            Proc.makeCurrent(proc);
            break;
        }
    }

    lock.release();

    Proc.arch.returnFromTrap();
}

pub fn addProc(proc: *Proc) !void {
    lock.aquire();
    defer lock.release();

    try proc_list.append(gpa, proc);
}
