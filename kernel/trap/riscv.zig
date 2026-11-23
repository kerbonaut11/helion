const std = @import("std");
const kernel = @import("kernel");
const VirtAddr = kernel.mem.VirtAddr;
const Thread = kernel.Thread;
const csr = kernel.riscv.csr;
const mem = kernel.mem;
const trap = kernel.trap;
const irq = kernel.trap.irq;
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
    tval: usize,
    cause: csr.Cause,

    pub fn init() Regs {
        return std.mem.zeroInit(Regs, .{
            .status = csr.Status{
                .supervisor_interrupt_enable = false,
                .supervisor_interrupt_enable_prev = true,
                .trap_from_supervisor = false,
                .access_user_memory = true,
            },
        });
    }

    pub fn setStackPtr(regs: *Regs, val: VirtAddr) void {regs.sp = val;} 
    pub fn getStackPtr(regs: *Regs) VirtAddr {return regs.sp;} 
    pub fn setPc(regs: *Regs, val: VirtAddr) void {regs.pc = val;} 
    pub fn getPc(regs: *Regs) VirtAddr {return regs.pc;} 
    pub fn setReturn(regs: *Regs, val: usize) void {regs.a0 = val;} 
};


pub fn init() void {
    csr.set(.sstatus, 1 << @bitOffsetOf(csr.Status, "access_user_memory"));
    csr.clear(.sstatus, 1 << @bitOffsetOf(csr.Status, "supervisor_interrupt_enable"));
    csr.write(.sie, std.math.maxInt(usize));
    csr.write(.stvec, @intFromPtr(&trapHandler));
}

pub fn interruptEnable(on: bool) void {
    const bit = 1 << @bitOffsetOf(csr.Status, "supervisor_interrupt_enable");
    if (on) csr.set(.sstatus, bit) else csr.clear(.sstatus, bit);
}

pub fn interruptEnabled() bool {
    return csr.read(.sstatus).supervisor_interrupt_enable;
}

pub fn waitForInterrupt() void {
    const timer_irq_bit = @as(usize, 1) << @truncate(@intFromEnum(csr.Cause.timer_interrupt));
    csr.clear(.sie, timer_irq_bit);
    defer csr.set(.sie, timer_irq_bit);

    asm volatile ("wfi");

    const prev = trap.interruptEnable(true);
    _ = trap.interruptEnable(prev);
}

const save_xregs = .{
    "ra", "gp",
    "t0", "t1", "t2", 
    "s0", "s1",
    "a0", "a1", "a2", "a3", "a4", "a5", "a6", "a7",
    "s2", "s3", "s4", "s5", "s6", "s7", "s8", "s9", "s10", "s11",
    "t3", "t4",
};


const restore_xregs = save_xregs ++ .{"tp", "sp", "t5", "t6"};


/// Handler for both interrupts, sycalls and exceptions.
/// Saves registers to Thread.regs
export fn trapHandler() align(4) callconv(.naked) void {
    // code that stores ever xreg except x1 and tp
    comptime var store_xreg_asm: []const u8 = "\n";

    inline for (save_xregs) |reg| {
        store_xreg_asm = store_xreg_asm ++ std.fmt.comptimePrint("sd {s}, {}(sp)\n", .{reg, @offsetOf(Regs, reg)});
    }

    asm volatile (
        // restore pointer to current cpu
        \\ csrrw tp, sscratch, tp

        // temporary registers
        \\ sd t5, %[cpu_scratch_offset](tp)
        \\ sd t6, %[cpu_scratch_offset]+8(tp)
        \\ sd sp, %[cpu_scratch_offset]+16(tp)

        \\ ld t6, %[cpu_thread_offset](tp)

        // load stack top if from user
        \\ csrr t5, sstatus
        \\ andi t5, t5, %[from_supervisor_bit]
        \\ bnez t5, trapHandler.kernelSP
        \\ ld sp, %[thread_stack_top_offset](t6)
        \\ trapHandler.kernelSP:

        \\ addi sp, sp, -%[regs_size]

        ++ store_xreg_asm ++

        \\ mv a0, sp

        // jump to inner handler
        \\ j trapHandlerInner
        :: [thread_stack_top_offset] "i" (@offsetOf(Thread, "kernel_stack_top")),
           [from_supervisor_bit] "i" (1 << @bitOffsetOf(csr.Status, "trap_from_supervisor")),
           [cpu_thread_offset] "i" (@offsetOf(Cpu, "thread")),
           [cpu_scratch_offset] "i" (@offsetOf(Cpu, "scratch")),
           [regs_size] "i" (@sizeOf(Regs))
    );
}

fn finalizeRegs(regs: *Regs) void {
    regs.pc = csr.read(.sepc);
    regs.status = csr.read(.sstatus);
    regs.tval = csr.read(.stval);
    regs.cause = csr.read(.scause);

    regs.t5 = Cpu.current().scratch[0];
    regs.t6 = Cpu.current().scratch[1];
    regs.sp = Cpu.current().scratch[2];
    regs.tp = csr.read(.sscratch);
    csr.write(.sscratch, @intFromPtr(Cpu.current()));

    const cause = csr.read(.scause);
    // make pc point to next, not current, instruction
    if (cause == .ecall_from_u_mode) regs.pc += 4; 
    // assume all breakpoint are encoded as c.ebreak
    if (cause == .breakpoint) regs.pc += 2; 
} 

export fn trapHandlerInner(regs: *Regs) callconv(.c) noreturn {
    finalizeRegs(regs);

    if (regs.cause.isInterrupt()) csr.clear(.sip, @as(usize, 1) << @truncate(@intFromEnum(regs.cause)));

    if (regs.status.trap_from_supervisor and !regs.cause.isInterrupt()) handleKernelException(regs, regs.cause);

    switch (regs.cause) {
        .ecall_from_u_mode => {
            const args: [6]usize = .{
                regs.a1, regs.a2, regs.a3,
                regs.a4, regs.a5, regs.a6,
            };
            const num: syscall.Number = @enumFromInt(regs.a0);
            regs.a0 = syscall.do(num, args);
        },

        .load_page_fault,
        .store_page_fault,
        .instruction_page_fault => trap.handlePageFault(regs.tval, regs.cause.toPageFaultCause()),

        .timer_interrupt => {
            Thread.schedule.timerInterrupt();
        },

        .external_interrupt => {
            irq.do();
        },

        else => std.debug.panicExtra(regs.pc, "todo: handle {} (stval: {x})", .{regs.cause, regs.tval})
    }

    ret(regs);
}

fn handleKernelException(regs: *Regs, cause: csr.Cause) noreturn {
    switch (cause) {
        .load_page_fault,
        .store_page_fault,
        .instruction_page_fault => trap.handleKernelPageFault(regs, regs.tval, regs.cause.toPageFaultCause()),
        else => std.debug.panicExtra(regs.pc, "kernel exception {} at {x} (tval: {x})", .{cause, regs.pc, regs.tval}),
    }
}

/// Switch to user mode / return from exception/syscall
pub fn ret(regs: *const Regs) noreturn {
    csr.write(.sepc, regs.pc);
    csr.write(.sstatus, @bitCast(regs.status));

    comptime var restore_regs_asm: []const u8 = "";
    inline for (restore_xregs) |reg| {
        restore_regs_asm = restore_regs_asm ++ std.fmt.comptimePrint("ld {s}, {}(t6)\n", .{reg, @offsetOf(Regs, reg)});
    }

    asm volatile (
        restore_regs_asm ++
        \\ sret
        :: [x] "{t6}" (regs)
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
