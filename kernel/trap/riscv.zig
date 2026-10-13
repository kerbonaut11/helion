const std = @import("std");
const kernel = @import("kernel");
const VirtAddr = kernel.mem.VirtAddr;
const Thread = kernel.Thread;
const csr = kernel.riscv.csr;
const mem = kernel.mem;
const irq = kernel.trap.irq;
const syscall = kernel.syscall;
const Cpu = kernel.Cpu;
const debug = kernel.debug;
const Regs = kernel.Thread.Regs;

pub fn init() void {
    csr.set(.sstatus, 1 << @bitOffsetOf(csr.Status, "access_user_memory"));
    csr.clear(.sstatus, 1 << @bitOffsetOf(csr.Status, "supervisor_interrupt_enable"));
    csr.write(.sie, std.math.maxInt(usize));
    csr.write(.stvec, @intFromPtr(&trapHandler));
}

/// Handler for both interrupts, sycalls and exceptions.
/// Saves registers to Thread.regs
export fn trapHandler() align(4) callconv(.naked) void {
    // code that stores ever xreg except x1 and tp
    comptime var store_xreg_asm: []const u8 = "\n";

    inline for (2..32) |i| {
        if (i == Regs.tp_idx) continue;
        store_xreg_asm = store_xreg_asm ++ std.fmt.comptimePrint("sd x{}, {}(x1)\n", .{i, Regs.xregOffset(i)});
    }

    asm volatile (
        // restore pointer to current cpu
        \\ csrrw tp, sscratch, tp
        // load pointer to thread in x1
        \\ sd x1, %[cpu_scratch_offset](tp)
        \\ ld x1, %[cpu_thread_offset](tp)

        ++ store_xreg_asm ++

        // store user tp
        \\ csrrw t0, sscratch, tp
        \\ sd t0, %[tp_offset](x1)
        // store user x1
        \\ ld t0, %[cpu_scratch_offset](tp)
        \\ sd t0, %[x1_offset](x1)

        // load top of kernel stack
        \\ csrr t0, sstatus
        \\ andi t0, t0, %[from_supervisor_bit]
        \\ bnez t0, trapHandler.end
        \\ ld sp, %[stack_end_offset](x1)

        // jump to inner handler
        \\ trapHandler.end:
        \\ j trapHandlerInner
        :: [stack_end_offset] "i" (@offsetOf(Thread, "kernel_stack_top")),
           [from_supervisor_bit] "i" (1 << @bitOffsetOf(csr.Status, "trap_from_supervisor")),
           [cpu_thread_offset] "i" (@offsetOf(Cpu, "thread")),
           [cpu_scratch_offset] "i" (@offsetOf(Cpu, "scratch")),
           [x1_offset] "i" (Regs.xregOffset(1)),
           [tp_offset] "i" (Regs.xregOffset(Regs.tp_idx)),
    );

}

export fn trapHandlerInner() noreturn {
    const thread = Thread.current();

    const cause = csr.read(.scause);
    const tval = csr.read(.stval);
    thread.regs.pc = csr.read(.sepc);
    thread.regs.status = csr.read(.sstatus);

    // make pc point to next, not current, instruction
    if (cause == .ecall_from_u_mode) thread.regs.pc += 4; 
    // assume all breakpoint are encoded as c.ebreak
    if (cause == .breakpoint) thread.regs.pc += 2; 

    if (cause.isInterrupt()) csr.clear(.sip, @as(usize, 1) << @truncate(@intFromEnum(cause)));

    if (thread.regs.status.trap_from_supervisor and !cause.isInterrupt()) {
        if ((cause == .store_page_fault or cause == .load_page_fault) and !mem.isKernelAddr(tval)) {
            std.debug.panic("todo: user memory fault at {x} (addr: {})", .{thread.regs.pc, tval});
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
            ret();
        },

        .timer_interrupt => Thread.schedule.timerInterrupt(),

        .external_interrupt => {
            irq.do();
            ret();
        },

        else => std.debug.panicExtra(
            csr.read(.sepc),
            "todo: handle {} (stval: {x}, thread: {f})",
            .{cause, csr.read(.stval), thread.id}
        )
    }
}

/// Switch to user mode / return from exception/syscall
pub fn ret() noreturn {
    const thread = Thread.current();

    csr.write(.sepc, thread.regs.pc);
    csr.write(.sstatus, @bitCast(thread.regs.status));

    comptime var restore_regs_asm: []const u8 = "";

    comptime {
        for (0..32) |i| {
            const offset = Regs.xregOffset(i);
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
