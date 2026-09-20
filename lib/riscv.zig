const std = @import("std");
const helion = @import("root.zig");
const syscall = helion.syscall;

pub fn syscall0(num: usize) usize {
    return asm volatile (
        \\ ecall
        : [ret] "={a0}" (->usize)
        : [num] "{a0}" (num),
        : .{.memory = true}
    );
}

pub fn syscall1(num: usize, a0: usize) usize {
    return asm volatile (
        \\ ecall
        : [ret] "={a0}" (->usize)
        : [num] "{a0}" (num),
          [a0] "{a1}" (a0)
        : .{.memory = true}
    );
}

pub fn syscall2(num: usize, a0: usize, a1: usize) usize {
    return asm volatile (
        \\ ecall
        : [ret] "={a0}" (->usize)
        : [num] "{a0}" (num),
          [a0] "{a1}" (a0),
          [a1] "{a2}" (a1),
        : .{.memory = true}
    );
}

pub fn syscall3(num: usize, a0: usize, a1: usize, a2: usize) usize {
    return asm volatile (
        \\ ecall
        : [ret] "={a0}" (->usize)
        : [num] "{a0}" (num),
          [a0] "{a1}" (a0),
          [a1] "{a2}" (a1),
          [a2] "{a3}" (a2),
        : .{.memory = true}
    );
}

pub fn syscall4(num: usize, a0: usize, a1: usize, a2: usize, a3: usize) usize {
    return asm volatile (
        \\ ecall
        : [ret] "={a0}" (->usize)
        : [num] "{a0}" (num),
          [a0] "{a1}" (a0),
          [a1] "{a2}" (a1),
          [a2] "{a3}" (a2),
          [a3] "{a4}" (a3),
        : .{.memory = true}
    );
}

pub fn syscall5(num: usize, a0: usize, a1: usize, a2: usize, a3: usize, a4: usize) usize {
    return asm volatile (
        \\ ecall
        : [ret] "={a0}" (->usize)
        : [num] "{a0}" (num),
          [a0] "{a1}" (a0),
          [a1] "{a2}" (a1),
          [a2] "{a3}" (a2),
          [a3] "{a4}" (a3),
          [a4] "{a5}" (a4),
        : .{.memory = true}
    );
}

pub fn syscall6(num: usize, a0: usize, a1: usize, a2: usize, a3: usize, a4: usize, a5: usize) usize {
    return asm volatile (
        \\ ecall
        : [ret] "={a0}" (->usize)
        : [num] "{a0}" (num),
          [a0] "{a1}" (a0),
          [a1] "{a2}" (a1),
          [a2] "{a3}" (a2),
          [a3] "{a4}" (a3),
          [a4] "{a5}" (a4),
          [a5] "{a6}" (a5),
        : .{.memory = true}
    );
}

pub fn ipc(op: syscall.Number, thread: helion.Thread, comptime num_word_in: usize, in: [*]const usize, comptime num_word_out: usize, out: [*]usize) usize {
    comptime var clobber = std.builtin.assembly.Clobbers{.memory = true};
    comptime var code: []const u8 = "";
    const regs = .{"a2", "a3", "a4", "a5", "a6", "a7"};

    inline for (0..num_word_in) |i| {
        code = code ++ std.fmt.comptimePrint("ld {s}, {}(s0)\n", .{regs[i], i*@sizeOf(usize)});
        @field(clobber, regs[i]) = true;
    }

    code = code ++ "ecall\n";

    inline for (0..num_word_out) |i| {
        code = code ++ std.fmt.comptimePrint("sd {s}, {}(s1)\n", .{regs[i], i*@sizeOf(usize)});
        @field(clobber, regs[i]) = true;
    }


    return asm volatile (
        code
        : [ret] "={a0}" (->usize)
        : [num] "{a0}" (op),
          [thread] "{a1}" (thread),
          [in] "{s0}" (in),
          [out] "{s1}" (out),
        : clobber
    );
}
