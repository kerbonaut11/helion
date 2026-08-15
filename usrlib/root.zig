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

        fn syscall6(num: usize, a0: usize, a1: usize, a2: usize, a3: usize, a4: usize, a5: usize) isize {
            return asm volatile (
                \\ ecall
                : [ret] "={a0}" (->isize)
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
    },

    else => struct {},
};

/// Permissions for mmap
pub const MemProt = packed struct(usize) {
    read: bool,
    write: bool,
    exec: bool,
    _pad: u61 = 0,
};

/// Flags for mmap
pub const MapFlags = packed struct(usize) {
    /// Not backed by fd
    anonymous: bool,
    /// Map at exact address
    fixed: bool = false,
    _pad: u62 = 0,
};

pub const SyscallNumber = enum(usize) {
    write,
    mmap,
    _,
};

pub const FileDesc = enum(u32) {
    stdout = 1,
    invalid = std.math.maxInt(u32),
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
