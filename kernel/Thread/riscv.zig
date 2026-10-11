const std = @import("std");
const kernel = @import("kernel");
const VirtAddr = kernel.mem.VirtAddr;
const Thread = kernel.Thread;
const csr = kernel.riscv.csr;
const mem = kernel.mem;
const syscall = kernel.syscall;
const Cpu = kernel.Cpu;
const debug = kernel.debug;

pub const Regs = struct {
    x: [32]usize,
    pc: VirtAddr,
    status: csr.Status,

    pub const tp_idx = 4;
    pub const a0_idx = 10;

    pub fn init() Regs {
        return .{
            .pc = 0,
            .x = @splat(0),
            .status = csr.Status{
                .supervisor_interrupt_enable = false,
                .supervisor_interrupt_enable_prev = true,
                .trap_from_supervisor = false,
                .access_user_memory = true,
            },
        };
    }

    pub fn copyMessage(sender: *Thread, receiver_regs: *Regs) void {
        sender.regs.setResult(0);

        receiver_regs.x[a0_idx] = @intCast(@intFromEnum(sender.id));

        for (a0_idx+1..a0_idx+8) |i| {
            receiver_regs.x[i] = sender.regs.x[i];
        }
    }

    pub fn setResult(regs: *Regs, val: usize) void {
        regs.x[a0_idx] = val;
    }

    /// Offset of thread.regs.x[i]
    pub inline fn xregOffset(i: usize) usize {
        return @offsetOf(Thread, "regs") + @offsetOf(Regs, "x") + i*@sizeOf(usize);
    }
};
