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
    ra: usize,
    sp: usize,
    gp: usize,
    tp: usize,
    t0: usize,
    t1: usize,
    t2: usize,
    s0: usize,
    s1: usize,
    a0: usize,
    a1: usize,
    a2: usize,
    a3: usize,
    a4: usize,
    a5: usize,
    a6: usize,
    a7: usize,
    s2: usize,
    s3: usize,
    s4: usize,
    s5: usize,
    s6: usize,
    s7: usize,
    s8: usize,
    s9: usize,
    s10: usize,
    s11: usize,
    t3: usize,
    t4: usize,
    t5: usize,
    t6: usize,
    pc: VirtAddr,
    status: csr.Status,

    pub const sp_idx = 2;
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

    pub fn setSP(regs: *Regs, sp: usize) void {
        regs.x[sp_idx] = sp;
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
};

/// State of registers in kernel mode
pub const KernelRegs = struct {
    s0: usize,
    s1: usize,
    s2: usize,
    s3: usize,
    s4: usize,
    s5: usize,
    s6: usize,
    s7: usize,
    s8: usize,
    s9: usize,
    s10: usize,
    s11: usize,
    ra: usize,
    sp: usize,

    pub fn init(sp: usize, func: *const fn () callconv(.c) void) KernelRegs {
        return std.mem.zeroInit(KernelRegs, .{.sp = sp, .ra = @intFromPtr(func)});
    }
};

pub inline fn contextSwitch(old: *Thread, new: *Thread) void {
    switchInner(&old.kernel_regs, &new.kernel_regs);
}

extern fn switchInner(old: *KernelRegs, new: *KernelRegs) callconv(.c) void;

comptime {
    var code: []const u8 = "\n";

    const reg_names = std.meta.fieldNames(KernelRegs).*;

    for (reg_names) |reg| {
        code = code ++ std.fmt.comptimePrint("sd {s}, {}(a0)\n", .{reg, @offsetOf(KernelRegs, reg)});
    }

    for (reg_names) |reg| {
        code = code ++ std.fmt.comptimePrint("ld {s}, {}(a1)\n", .{reg, @offsetOf(KernelRegs, reg)});
    }

    code = code ++ "ret\n";

    asm (
        \\.global switchInner;
        \\.type switchInner, @function;
        \\switchInner:
        ++ code
    );
}
