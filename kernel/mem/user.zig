//! User memory handling

const std = @import("std");
const kernel = @import("kernel");
const Thread = kernel.Thread;
const mem = kernel.mem;
const VirtAddr = kernel.mem.VirtAddr;

pub const AccesError = error{InvalidUserPtr};

/// Is user slice in lower memory
pub fn verifyInUserMemory(addr: VirtAddr, len: usize) !void {
    const end = std.math.add(usize, addr, len) catch return AccesError.InvalidUserPtr;
    if (mem.isKernelAddr(addr) or mem.isKernelAddr(end)) return AccesError.InvalidUserPtr;
}

pub fn copyFrom(comptime T: type, dest: []T, addr: VirtAddr, len: usize) !void {
    try verifyInUserMemory(addr, len);

    return userMemcpyWrapper(@ptrCast(dest), @as([*]u8, @ptrFromInt(addr))[0..len*@sizeOf(T)]);
}

pub fn copySingleFrom(comptime T: type, addr: VirtAddr) !T {
    var out: T = undefined;
    try copyFrom(T, @ptrCast(&out), addr, 1);
    return out;
}

pub fn copyTo(comptime T: type, src: []const T, addr: VirtAddr, len: usize) !void {
    try verifyInUserMemory(addr, len);

    return userMemcpyWrapper(@as([*]u8, @ptrFromInt(addr))[0..len*@sizeOf(T)], @ptrCast(src));
}

pub fn copySingleTo(comptime T: type, val: T, addr: VirtAddr) !void {
    try copyTo(T, @ptrCast(&val), addr, 1);
}


fn userMemcpyWrapper(dest: []u8, src: []const u8) !void {
    if (dest.len != src.len) {
        @panic("user copy length mismatch");
    }

    return switch (userMemcpy(dest.ptr, src.ptr, dest.len)) {
        0 => {},
        else => AccesError.InvalidUserPtr,
    };
}

extern fn userMemcpy(dest: [*]u8, src: [*]const u8, len: usize) u32;

comptime {
    asm (
        \\ .global userMemcpy
        \\ .global userMemcpyEnd
    );

    switch (kernel.arch) {
        .riscv => asm (
            \\userMemcpy:
            \\  add a2, a2, a1
            \\userMemcpyLoop:
            \\  beq a1, a2, userMemcpyEndOk
            \\  lb t0, (a1)
            \\  sb t0, (a0)
            \\  addi a0, a0, 1
            \\  addi a1, a1, 1
            \\  j userMemcpyLoop
            \\userMemcpyEndOk:
            \\  li a0, 0    
            \\userMemcpyEnd:
            \\  ret
        ),
    }
}

