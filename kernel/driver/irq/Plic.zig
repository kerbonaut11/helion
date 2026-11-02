const std = @import("std");
const kernel = @import("kernel");
const mem = kernel.mem;
const io = kernel.io;
const irq = kernel.trap.irq;
const Cpu = kernel.Cpu;
const Plic = @This();

const max_irqs = 1024;
const max_ctxs = 15871;
const irq_bit_set_words = max_irqs / @bitSizeOf(u32);

const Ctx = extern struct {
    priority_threshold: u32,
    claim_complete: u32,
    _pad: [0x1000-8]u8,
};

priorities: *volatile [max_irqs]u32,
pending: *volatile [irq_bit_set_words]u32,
/// Enable of source per context
enabled: []volatile [irq_bit_set_words]u32,
ctx: []volatile Ctx,

controller: irq.Controller,

const vtable = irq.Controller.VTable {
    .start = start,
    .end = end,
    .enable = enable
};

pub fn init(base: mem.PhysAddr) !*irq.Controller {
    const plic = try kernel.gpa.create(Plic);
    plic.* = .{
        .priorities = io.getPtr([max_irqs]u32, base),
        .pending = io.getPtr([irq_bit_set_words]u32, base + 0x1000),
        .enabled = io.getSlice([irq_bit_set_words]u32, base + 0x2000, Cpu.count() * 2),
        .ctx = io.getSlice(Ctx, base + 0x200000, Cpu.count() * 2),
        .controller = .{
            .vtable = &vtable,
        },
    };
    plic.route(8, Cpu.current().id);
    return &plic.controller;
}

pub fn route(plic: *Plic, irq_id: irq.Id, cpu: Cpu.Id) void {
    plic.priorities[irq_id] = 1;
    plic.ctx[cpuToCtx(cpu)].priority_threshold = 0;

    const bit_set = &plic.enabled[cpuToCtx(cpu)];
    bit_set[irq_id/32] |= @as(u32, 1) << @truncate(irq_id);
}

pub fn start(controller: *irq.Controller) ?irq.Id {
    const plic = controller.upcast(Plic);
    const id = plic.ctx[currentCtx()].claim_complete;
    return if (id == 0) null else id;
}

pub fn end(controller: *irq.Controller, id: irq.Id) void {
    const plic = controller.upcast(Plic);
    plic.priorities[id] = 1;
    plic.ctx[currentCtx()].claim_complete = id;
}

pub fn enable(controller: *irq.Controller, id: irq.Id, on: bool) void {
    const plic = controller.upcast(Plic);
    plic.priorities[id] = @intFromBool(on);
}

/// Each hart has context for S and M mode
fn cpuToCtx(cpu: Cpu.Id) u32 {
    return cpu.val*2 + 1;
}

fn currentCtx() u32 {
    return cpuToCtx(Cpu.current().id);
}
