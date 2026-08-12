//! Low level syscall API

const builtin = @import("builtin");
const std = @import("std");

const arch = switch (builtin.cpu.arch) {
    .riscv64 => struct {
        fn syscall0(num: usize) isize {
            return asm volatile (
                \\ ecall
                : [ret] "={a0}" (->isize)
                : [num] "{a0}" (num),
                : .{.memory = true}
            );
        }

        fn syscall1(num: usize, a0: usize) isize {
            return asm volatile (
                \\ ecall
                : [ret] "={a0}" (->isize)
                : [num] "{a0}" (num),
                  [a0] "{a1}" (a0)
                : .{.memory = true}
            );
        }

        fn syscall2(num: usize, a0: usize, a1: usize) isize {
            return asm volatile (
                \\ ecall
                : [ret] "={a0}" (->isize)
                : [num] "{a0}" (num),
                  [a0] "{a1}" (a0),
                  [a1] "{a2}" (a1),
                : .{.memory = true}
            );
        }

        fn syscall3(num: usize, a0: usize, a1: usize, a2: usize) isize {
            return asm volatile (
                \\ ecall
                : [ret] "={a0}" (->isize)
                : [num] "{a0}" (num),
                  [a0] "{a1}" (a0),
                  [a1] "{a2}" (a1),
                  [a2] "{a3}" (a2),
                : .{.memory = true}
            );
        }
    },

    else => struct {},
};

pub const SyscallNumber = enum(usize) {
    write,
    _,
};

pub const FileDesc = enum(i32) {
    stdout = 1,
    _,
};


pub inline fn syscall(comptime T: type, num: SyscallNumber, args: anytype) T {
    const num_args = @typeInfo(@TypeOf(args)).@"struct".fields.len;
    const func = @field(arch, std.fmt.comptimePrint("syscall{}", .{num_args}));

    var raw_args: std.meta.ArgsTuple(@TypeOf(func)) = undefined;
    raw_args[0] = @intFromEnum(num);

    inline for (0..num_args) |i| {
        raw_args[i+1] = switch (@typeInfo(@TypeOf(args[i]))) {
            .@"enum" => @intFromEnum(args[i]),
            .pointer => @intFromPtr(args[i]),
            else => @bitCast(args[i]),
        };
    }

    const res: isize = @call(.always_inline, func, raw_args);

    return switch (@typeInfo(T)) {
        else => @bitCast(res)
    };
}
