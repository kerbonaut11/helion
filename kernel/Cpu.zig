//! Contains information per logical cpu

const std = @import("std");
const kernel = @import("kernel");
const Atomic = kernel.sync.Atomic;
const Thread = kernel.Thread;
const Frame = kernel.mem.Frame;
const gpa = kernel.gpa;
const Cpu = @This();

pub const Id = struct {val: u32};

id: Id,
thread: ?*Thread,

/// Temporary storage for trap handler
scratch: [3]usize = @splat(0),

/// List of pages to add to LRU
lru_head: std.DoublyLinkedList = .{},

/// Initialize current cpu
pub fn init() !void {
    const cpu = try gpa.create(Cpu);
    cpu.* = .{
        .id = .{.val = @intCast(list.len)},
        .thread = null,
    };

    list.len += 1;
    list[list.len-1] = cpu;

    setCurrentPointer(cpu);
}

/// Number of cpus
pub fn count() usize {
    return list.len;
}

fn setCurrentPointer(cpu: *Cpu) void {
    switch (kernel.arch) {
        .riscv => {
            asm volatile ("mv tp, %[thread]" :: [thread] "r" (cpu));
            kernel.riscv.csr.write(.sscratch, @intFromPtr(cpu));
        }
    }
}

pub inline fn current() *Cpu {
    return switch (kernel.arch) {
        .riscv => asm("" : [tp] "={tp}" (->*Cpu)),
    };
}


const max_cpus = 64;
var list_buf: [max_cpus]*Cpu = undefined;
pub var list: []*Cpu = list_buf[0..0];
