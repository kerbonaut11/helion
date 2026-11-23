const std = @import("std");
const kernel = @import("kernel");
const VirtAddr = kernel.mem.VirtAddr;
const Thread = kernel.Thread;
const csr = kernel.riscv.csr;
const mem = kernel.mem;
const syscall = kernel.syscall;
const Cpu = kernel.Cpu;
const debug = kernel.debug;

/// State of registers in kernel mode
pub const Regs = struct {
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

    pub fn init(sp: usize, func: *const fn () callconv(.c) void) Regs {
        return std.mem.zeroInit(Regs, .{.sp = sp, .ra = @intFromPtr(func)});
    }
};

pub inline fn contextSwitch(old: *Thread, new: *Thread) void {
    switchInner(&old.regs, &new.regs);
}

extern fn switchInner(old: *Regs, new: *Regs) callconv(.c) void;

comptime {
    var code: []const u8 = "\n";

    const reg_names = std.meta.fieldNames(Regs).*;

    for (reg_names) |reg| {
        code = code ++ std.fmt.comptimePrint("sd {s}, {}(a0)\n", .{reg, @offsetOf(Regs, reg)});
    }

    for (reg_names) |reg| {
        code = code ++ std.fmt.comptimePrint("ld {s}, {}(a1)\n", .{reg, @offsetOf(Regs, reg)});
    }

    code = code ++ "ret\n";

    asm (
        \\.global switchInner;
        \\.type switchInner, @function;
        \\switchInner:
        ++ code
    );
}
