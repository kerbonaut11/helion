const std = @import("std");
const kernel = @import("kernel");
const VirtAddr = kernel.mem.VirtAddr;
const Thread = kernel.Thread;
const csr = kernel.riscv.csr;
const mem = kernel.mem;
const syscall = kernel.syscall;
const Cpu = kernel.Cpu;
const debug = kernel.debug;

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

/// Offset of thread.regs.x[i]
inline fn xregOffset(i: usize) usize {
    return @offsetOf(Thread, "regs") + @offsetOf(Regs, "x") + i*@sizeOf(usize);
}

/// Handler for both interrupts, sycalls and exceptions.
/// Saves registers to Thread.regs
export fn trapHandler() align(4) callconv(.naked) void {
    // code that stores ever xreg except x1 and tp
    comptime var store_xreg_asm: []const u8 = "\n";

    inline for (2..32) |i| {
        if (i == Regs.tp_idx) continue;
        store_xreg_asm = store_xreg_asm ++ std.fmt.comptimePrint("sd x{}, {}(x1)\n", .{i, xregOffset(i)});
    }

    asm volatile (
        // restore pointer to current cpu
        \\ csrrw tp, sscratch, tp
        // load pointer to thread in x1
        \\ sd x1, %[cpu_scratch_offset](tp)
        \\ ld x1, %[cpu_thread_offset](tp)

        ++ store_xreg_asm ++

        // store user tp
        \\ csrrw x2, sscratch, tp
        \\ sd x2, %[tp_offset](x1)
        // store user x1
        \\ ld x2, %[cpu_scratch_offset](tp)
        \\ sd x2, %[x1_offset](x1)

        // load top of kernel stack
        \\ csrr x2, sstatus
        \\ andi x2, x2, %[from_supervisor_bit]
        \\ bnez x2, trapHandler.end
        \\ ld sp, %[stack_end_offset](x1)

        // jump to inner handler
        \\ trapHandler.end:
        \\ j trapHandlerInner
        :: [stack_end_offset] "i" (@offsetOf(Thread, "kernel_stack_top")),
           [from_supervisor_bit] "i" (1 << @bitOffsetOf(csr.Status, "trap_from_supervisor")),
           [cpu_thread_offset] "i" (@offsetOf(Cpu, "thread")),
           [cpu_scratch_offset] "i" (@offsetOf(Cpu, "scratch")),
           [x1_offset] "i" (xregOffset(1)),
           [tp_offset] "i" (xregOffset(Regs.tp_idx)),
    );

}

export fn trapHandlerInner() noreturn {
    const thread = Thread.current();

    const cause = csr.Cause.read();
    thread.regs.pc = csr.read(.sepc);
    thread.regs.status = csr.Status.read();

    std.log.debug("{any}", .{thread.regs});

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
            const offset = xregOffset(i);
            restore_regs_asm = restore_regs_asm ++ std.fmt.comptimePrint("ld x{}, {}(x31)\n", .{i, offset});
        }
    }

    asm volatile (
        restore_regs_asm ++
        \\ sret
        :: [s] "{x31}" (Thread.current())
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
