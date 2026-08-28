//! Low level syscall API

const builtin = @import("builtin");
const std = @import("std");

const arch = switch (builtin.cpu.arch) {
    .riscv64 => struct {
        fn syscall0(num: usize) usize {
            return asm volatile (
                \\ ecall
                : [ret] "={a0}" (->usize)
                : [num] "{a0}" (num),
                : .{.memory = true}
            );
        }

        fn syscall1(num: usize, a0: usize) usize {
            return asm volatile (
                \\ ecall
                : [ret] "={a0}" (->usize)
                : [num] "{a0}" (num),
                  [a0] "{a1}" (a0)
                : .{.memory = true}
            );
        }

        fn syscall2(num: usize, a0: usize, a1: usize) usize {
            return asm volatile (
                \\ ecall
                : [ret] "={a0}" (->usize)
                : [num] "{a0}" (num),
                  [a0] "{a1}" (a0),
                  [a1] "{a2}" (a1),
                : .{.memory = true}
            );
        }

        fn syscall3(num: usize, a0: usize, a1: usize, a2: usize) usize {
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

        fn syscall4(num: usize, a0: usize, a1: usize, a2: usize, a3: usize) usize {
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

        fn syscall5(num: usize, a0: usize, a1: usize, a2: usize, a3: usize, a4: usize) usize {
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

        fn syscall6(num: usize, a0: usize, a1: usize, a2: usize, a3: usize, a4: usize, a5: usize) usize {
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
    },

    else => struct {},
};

pub const SyscallNumber = enum(usize) {
    print_debug,
    map,
    share_mem,

    new_thread,
    yield,

    send,
    receive,

    _,
};

pub const AddrSpaceId = enum(i32) {
    self = std.math.minInt(i32),
    _,
};

pub const ThreadId = enum(i32) {
    nil = -1,
    _,
};


/// Header of init executable.
/// Segments are page aligned and right after each other in the file and memory
/// so only sizes are needed.
/// Sizes need to be encoded as pointers because they are provided by linker
pub const InitHeader = extern struct {
    /// Start of mapping in virtual memory
    pub const base_addr: usize = 0x10000; 

    pub const magic_val: u32 = @bitCast(@as([4]u8, "init".*));

    magic: u32 = magic_val,

    text_size: *const anyopaque,
    ro_data_size: *const anyopaque,
    data_size: *const anyopaque,
    bss_size: *const anyopaque,

    entry: *const anyopaque,
};



pub inline fn syscall(comptime T: type, num: SyscallNumber, args: anytype) T {
    const num_args = @typeInfo(@TypeOf(args)).@"struct".fields.len;
    const func = @field(arch, std.fmt.comptimePrint("syscall{}", .{num_args}));

    var raw_args: std.meta.ArgsTuple(@TypeOf(func)) = undefined;
    raw_args[0] = @intFromEnum(num);

    inline for (0..num_args) |i| {
        raw_args[i+1] = toWord(args[i]);
    }

    const res: usize = @call(.always_inline, func, raw_args);

    return formWord(T, res);
}


pub fn printDebug(msg: []const u8) void {
    _ = syscall(isize, .print_debug, .{msg.ptr, msg.len});
}

/// Flags for mmap
pub const MapFlags = packed struct(usize) {
    read: bool = true,
    write: bool = false,
    exec: bool = false,

    _pad: u61 = 0,
};

pub fn map(addr: *anyopaque, len: usize, flags: MapFlags) isize {
    return syscall(isize, .map, .{addr, len, flags});
}

pub fn shareMem(dest_addr_space: AddrSpaceId, dest_addr: *anyopaque, src_addr: *anyopaque, len: usize, flags: MapFlags) isize {
    return syscall(isize, .share_mem, .{dest_addr_space, dest_addr, src_addr, len, flags});
}

pub const NewThreadArgs = extern struct {
    /// IN address of _start function
    entry: usize, 

    /// IN Create new address space
    new_address_space: bool,

    /// OUT Id of new thread
    thread_id: ThreadId = undefined,

    /// OUT Id of address space of child thread
    new_address_space_id: AddrSpaceId = undefined,
};

pub fn newThread(args: *NewThreadArgs) isize {
    return syscall(isize, .new_thread, .{args});
}

pub fn yield() void {
    _ = yieldTo(.nil);
}

pub fn yieldTo(thread: ThreadId) isize {
    return syscall(isize, .yield, .{thread});
}

/// Convert val to syscall arg / message word
pub inline fn toWord(val: anytype) usize {
    var word: usize = 0;
    @memcpy(std.mem.asBytes(&word)[0..@sizeOf(@TypeOf(val))], std.mem.asBytes(&val));
    return word;
}

/// Convert syscall arg / message word to val
pub inline fn formWord(comptime T: type, word: usize) T {
    var val: T = undefined;
    @memcpy(std.mem.asBytes(&val), std.mem.asBytes(&word)[0..@sizeOf(T)]);
    return val;
}
