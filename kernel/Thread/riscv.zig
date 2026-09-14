const std = @import("std");
const kernel = @import("kernel");
const VirtAddr = kernel.mem.VirtAddr;
const Thread = kernel.Thread;
const csr = kernel.riscv.csr;
const mem = kernel.mem;
const syscall = kernel.syscall;
const debug = kernel.debug;

const num_regs = 32;
pub fn initInterrupts() void {
    csr.set(.sstatus, 1 << @bitOffsetOf(csr.Status, "access_user_memory"));
    csr.clear(.sstatus, 1 << @bitOffsetOf(csr.Status, "supervisor_interrupt_enable"));
    csr.write(.sie, std.math.maxInt(usize));
    csr.write(.stvec, @intFromPtr(&trapHandler));
}

pub const Regs = struct {
    x: [32]usize,
    pc: VirtAddr,
    status: csr.Status,

    const tp_idx = 4;
    const a0_idx = 10;

    /// return offset of Frame.field from tp/current threadess pointer
    inline fn fieldOffsetTP(comptime field: []const u8) usize {
        return @offsetOf(Thread, "regs") + @offsetOf(Regs, field);
    }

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
};

/// Value of scause

/// Handler for both interrupts, sycalls and exceptions.
/// Saves registers to Thread.regs
export fn trapHandler() align(4) callconv(.naked) void {
    asm volatile (
        // load tp and backup user tp
        \\ csrrw tp, sscratch, tp
    );

    inline for (0..32) |i| {
        if (i == Regs.tp_idx) continue;

        const offset = Regs.fieldOffsetTP("x") + i*@sizeOf(usize);
        asm volatile (
            std.fmt.comptimePrint("sd x{}, {}(tp)", .{i, offset})
        );
    }

    asm volatile (
        // store user tp
        \\ csrrw t0, sscratch, tp
        \\ sd t0, %[offset](tp)
        :: [offset] "i" (Regs.fieldOffsetTP("x") + Regs.tp_idx*@sizeOf(usize))
    );

    asm volatile (
        // load top of kernel stack if
        \\ csrr t0, sstatus
        \\ andi t0, t0, %[from_supervisor_bit]
        \\ bnez t0, trapHandler.end
        \\ ld sp, %[stack_end_offset](tp)

        // jump to inner handler
        \\ trapHandler.end:
        \\ j trapHandlerInner
        :: [stack_end_offset] "i" (@offsetOf(Thread, "kernel_stack_top")),
           [from_supervisor_bit] "i" (1 << @bitOffsetOf(csr.Status, "trap_from_supervisor"))
    );

}

export fn trapHandlerInner() noreturn {
    const thread = Thread.current();

    const cause = csr.Cause.read();
    thread.regs.pc = csr.read(.sepc);
    thread.regs.status = csr.Status.read();

    // make pc point to next, not current, instruction
    if (cause == .ecall_from_u_mode) thread.regs.pc += 4; 
    // assume all breakpoint are encoded as c.ebreak
    if (cause == .breakpoint) thread.regs.pc += 2; 

    if (cause.isInterrupt()) csr.clear(.sip, @as(usize, 1) << @truncate(@intFromEnum(cause)));

    if (thread.regs.status.trap_from_supervisor and !cause.isInterrupt()) {
        if ((cause == .store_page_fault or cause == .load_page_fault) and !mem.isKernelAddr(csr.read(.stval))) {
            std.debug.panic("todo: user memory fault at {x}", .{thread.regs.pc});
        }

        // Breakpoint trap used to save registers 
        if (cause == .breakpoint) {
            // new_thread stored in a0
            const new_thread: *Thread = @ptrFromInt(thread.regs.x[Regs.a0_idx]);
            // new_state stored in a1
            const new_state: Thread.State = @enumFromInt(thread.regs.x[Regs.a0_idx+1]);
            new_thread.switchTo(new_state);
        }

        std.debug.panicExtra(null, "kernel exception {} at {x} (stval: {x})", .{cause, thread.regs.pc, csr.read(.stval)});
    }

    switch (cause) {
        .ecall_from_u_mode => {
            const args: [6]usize = thread.regs.x[Regs.a0_idx+1..Regs.a0_idx+7].*;
            const num: syscall.Number = @enumFromInt(thread.regs.x[Regs.a0_idx]);
            thread.regs.x[Regs.a0_idx] = syscall.do(num, args);
            returnFromTrap();
        },

        .s_timer_interrupt => Thread.schedule.timerInterrupt(),

        else => std.debug.panicExtra(
            csr.read(.sepc),
            "todo: handle {} (stval: {x}, thread: {f})",
            .{cause, csr.read(.stval), thread.id}
        )
    }
}

/// Switch to user mode / return from exception/syscall
pub fn returnFromTrap() noreturn {
    const thread = Thread.current();

    csr.write(.sepc, thread.regs.pc);
    csr.write(.sstatus, @bitCast(thread.regs.status));

    comptime var restore_regs_asm: []const u8 = "";

    comptime {
        for (0..32) |i| {
            if (i == Regs.tp_idx) continue;

            const offset = Regs.fieldOffsetTP("x") + i*@sizeOf(usize);
            restore_regs_asm = restore_regs_asm ++ std.fmt.comptimePrint("ld x{}, {}(tp)\n", .{i, offset});
        }

        const tp_offset = Regs.fieldOffsetTP("x") + Regs.tp_idx*@sizeOf(usize);
        restore_regs_asm = restore_regs_asm ++ std.fmt.comptimePrint("ld tp, {}(tp)\n", .{tp_offset});
    }

    asm volatile (
        restore_regs_asm ++
        \\ sret
    );

    unreachable;
}

pub fn switchInSyscall(new: *Thread, new_state: Thread.State) void {
    const current = Thread.current();

    const old_regs = current.regs;

    asm volatile (
        \\ ebreak
        :: [new] "{a0}" (new),
           [new_state] "{a1}" (new_state)
        : .{.memory = true}
    );

    current.regs = old_regs;
}
