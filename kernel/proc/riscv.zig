const std = @import("std");
const kernel = @import("kernel");
const VirtAddr = kernel.mem.VirtAddr;
const Proc = kernel.Proc;
const csr = kernel.riscv.csr;
const mem = kernel.mem;

const num_regs = 32;
const tp_reg_idx = 4;

pub fn initInterrupts() void {
    csr.write(.sie, 0);
    csr.write(.stvec, @intFromPtr(&handler));
}

pub const Regs = struct {
    gp_regs: [32]usize,
    pc: VirtAddr,
    status: Status,

    /// return offset of Frame.field from tp/current process pointer
    inline fn fieldOffsetTP(comptime field: []const u8) usize {
        return @offsetOf(Proc, "regs") + @offsetOf(Regs, field);
    }

    pub fn init() Regs {
        return .{
            .pc = 0,
            .gp_regs = @splat(0),
            .status = std.mem.zeroes(Status),
        };
    }
};

/// Value of scause
const Cause = enum(usize) {
    pub const interrupt_bit = 1 << 63;

    s_software_interrupt       = interrupt_bit|1,
    m_software_interrupt       = interrupt_bit|3,
    s_timer_interrupt          = interrupt_bit|5,
    m_timer_interrupt          = interrupt_bit|7,
    s_external_interrupt       = interrupt_bit|9,
    m_external_interrupt       = interrupt_bit|11,
    counter_overflow_interrupt = interrupt_bit|13,

    instruction_addres_misalinged = 0,
    instruction_acces_fault,
    illegal_instruction,
    breakpoint,
    load_addres_misaligned,
    load_acces_fault,
    store_addres_misaligned,
    store_acces_fault,
    /// Syscall
    ecall_from_u_mode,
    ecall_from_s_mode,
    ecall_from_m_mode = 11,
    instruction_page_fault,
    load_page_fault,
    store_page_fault = 15,
    double_trap,
    software_check = 18,
    hardware_error,
    _,

    pub fn read() Cause {
        return @enumFromInt(csr.read(.scause));
    }

    pub fn isInterrupt(cause: Cause) bool {
        return @intFromEnum(cause) & interrupt_bit != 0;
    }
};

/// Value of sstatus
const Status = packed struct(usize) {
    _pad0: u8,
    /// Trap originated from kernel
    interrupt_from_supervisor: bool,
    _pad1: u55,

    pub fn read() Status {
        return @bitCast(csr.read(.sstatus));
    }
};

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

    const cause = Cause.read();
    proc.regs.pc = csr.read(.sepc);
    proc.regs.status = Status.read();

    // make pc point to next, not current, instruction
    if (cause == .ecall_from_u_mode) proc.regs.pc += 4; 

    if (proc.regs.status.interrupt_from_supervisor and !cause.isInterrupt()) {
        std.debug.panicExtra(null, "kernel exception {} at {x} (stval: {x})", .{cause, proc.regs.pc, csr.read(.stval)});
    }

    switch (cause) {
        .ecall_from_u_mode => @panic("todo syscall"),
        else => {}
    }


    @panic("todo");
}

/// Switch to user mode / return from exception/syscall
pub fn returnFromInterrupt() noreturn {
    const proc = Proc.current();

    csr.write(.sscratch, @intFromPtr(proc));
    csr.write(.sepc, proc.regs.pc);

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
