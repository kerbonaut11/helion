const std = @import("std");
const kernel = @import("kernel");
const VirtAddr = kernel.mem.VirtAddr;
const Proc = kernel.Proc;
const csr = kernel.riscv.csr;
const mem = kernel.mem;

const num_regs = 32;
const tp_reg_idx = 4;

pub fn initInterrupts() void {
    csr.set(.sstatus, 1 << @bitOffsetOf(csr.Status, "access_user_memory"));
    csr.clear(.sstatus, 1 << @bitOffsetOf(csr.Status, "supervisor_interrupt_enable"));
    csr.write(.sie, 0);
    csr.write(.stvec, @intFromPtr(&handler));
}

pub const Regs = struct {
    gp_regs: [32]usize,
    pc: VirtAddr,
    status: csr.Status,

    /// return offset of Frame.field from tp/current process pointer
    inline fn fieldOffsetTP(comptime field: []const u8) usize {
        return @offsetOf(Proc, "regs") + @offsetOf(Regs, field);
    }

    pub fn init() Regs {
        return .{
            .pc = 0,
            .gp_regs = @splat(0),
            .status = csr.Status{
                .supervisor_interrupt_enable = false,
                .supervisor_interrupt_enable_prev = false,
                .trap_from_supervisor = false,
                .access_user_memory = true,
            },
        };
    }
};

/// Value of scause

/// Handler for both interrupts, sycalls and exceptions.
/// Saves registers to Proc.regs
export fn handler() align(4) callconv(.naked) void {
    asm volatile (
        // load tp and backup user tp
        \\ csrrw tp, sscratch, tp
    );

    inline for (0..32) |i| {
        if (i == tp_reg_idx) continue;

        const offset = Regs.fieldOffsetTP("gp_regs") + i*@sizeOf(usize);
        asm volatile (
            std.fmt.comptimePrint("sd x{}, {}(tp)", .{i, offset})
        );
    }

    asm volatile (
        // store user tp
        \\ csrr t0, sscratch
        \\ sd t0, %[offset](tp)
        :: [offset] "i" (Regs.fieldOffsetTP("gp_regs") + tp_reg_idx*@sizeOf(usize))
    );

    asm volatile (
        // jump to inner handler
        \\ ld sp, %[stack_end_offset](tp)
        \\ j handlerInner
        :: [stack_end_offset] "i" (@offsetOf(Proc, "kernel_stack_top"))
    );

}

export fn handlerInner() void {
    const proc = Proc.current();

    const cause = csr.Cause.read();
    proc.regs.pc = csr.read(.sepc);
    proc.regs.status = csr.Status.read();

    // make pc point to next, not current, instruction
    if (cause == .ecall_from_u_mode) proc.regs.pc += 4; 

    if (proc.regs.status.trap_from_supervisor and !cause.isInterrupt()) {
        std.debug.panicExtra(null, "kernel exception {} at {x} (stval: {x})", .{cause, proc.regs.pc, csr.read(.stval)});
    }

    switch (cause) {
        .ecall_from_u_mode => @panic("todo syscall"),
        else => std.debug.panic("todo: handle {} (stval: {x})", .{cause, csr.read(.stval)})
    }
}

/// Switch to user mode / return from exception/syscall
pub fn returnFromTrap() noreturn {
    const proc = Proc.current();

    csr.write(.sepc, proc.regs.pc);
    csr.write(.sstatus, @bitCast(proc.regs.status));

    comptime var restore_regs_asm: []const u8 = "";

    comptime {
        for (0..32) |i| {
            if (i == tp_reg_idx) continue;

            const offset = Regs.fieldOffsetTP("gp_regs") + i*@sizeOf(usize);
            restore_regs_asm = restore_regs_asm ++ std.fmt.comptimePrint("ld x{}, {}(tp)\n", .{i, offset});
        }

        const tp_offset = Regs.fieldOffsetTP("gp_regs") + tp_reg_idx*@sizeOf(usize);
        restore_regs_asm = restore_regs_asm ++ std.fmt.comptimePrint("ld tp, {}(tp)\n", .{tp_offset});
    }

    asm volatile (
        restore_regs_asm ++
        \\ sret
    );

    unreachable;
}
