//! Contains information per logical cpu

const std = @import("std");
const kernel = @import("kernel");
const Atomic = kernel.sync.Atomic;
const gpa = kernel.gpa;
const Cpu = @This();

pub const Id = struct {val: u32};

id: Id,

/// Initialize current cpu
pub fn init() !*Cpu {
    const cpu = try gpa.create(Cpu);
    cpu.* = .{
        .id = .{.val = @intCast(list.len)},
    };

    list.len += 1;
    list[list.len-1] = cpu;

    return cpu;
}

const max_cpus = 64;
var list_buf: [max_cpus]*Cpu = undefined;
var list: []*Cpu = list_buf[0..0];
