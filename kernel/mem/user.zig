//! User memory handling

const std = @import("std");
const kernel = @import("kernel");
const Proc = kernel.Proc;
const mem = kernel.mem;
const VirtAddr = kernel.mem.VirtAddr;

pub const AccesError = error{InvalidUserPtr};

pub fn Slice(comptime T: type) type {
    return SliceGeneric(T, false);
}

pub fn SliceConst(comptime T: type) type {
    return SliceGeneric(T, true);
}

/// Is user slice in lower memory
pub fn verifyInUserMemory(addr: VirtAddr, len: usize) !void {
    const end = std.math.add(usize, addr, len) catch return AccesError.InvalidUserPtr;
    if (mem.isKernelAddr(addr) or mem.isKernelAddr(end)) return AccesError.InvalidUserPtr;
}

/// Slice to user memory
pub fn SliceGeneric(comptime T: type, comptime is_const: bool) type { return struct {
    ptr: if (is_const) []const T else []T,

    pub const Error = AccesError;

    pub fn len(slice: @This()) usize {
        return slice.ptr.len;
    }

    /// Return error if fault occured
    fn check() !void {
        const proc = Proc.current();
        if (!proc.user_memory_fault) return;

        proc.user_memory_fault = false;

        return Error.InvalidUserPtr;
    }

    pub fn sublice(slice: @This(), from: usize, to: usize) @This() {
        return .{.ptr = slice.ptr[from..to]};
    }

    pub fn init(addr: VirtAddr, length: usize) !@This() {
        try verifyInUserMemory(addr, length);
        if (!mem.isAligned(addr, @alignOf(T))) return Error.InvalidUserPtr;
        if (length % @sizeOf(T) != 0) return Error.InvalidUserPtr;

        return .{.ptr = @as([*]T, @ptrFromInt(addr))[0..length]};
    }


    /// Write val to element at idx of user slice
    /// Returns error if out of bounds
    pub fn set(slice: @This(), idx: usize, val: T) Error!void {
        if (idx >= slice.ptr.len) return error.InvalidUserPtr;
        slice.ptr[idx] = val;
        try check();
    }

    /// Reads element at idx of user slice
    /// Returns error if out of bounds
    pub fn get(slice: @This(), idx: usize) Error!T {
        if (idx >= slice.ptr.len) return error.InvalidUserPtr;
        const val = slice.ptr[idx];
        try check();
        return val;
    }

    /// Safely copy kernel memory to user memory
    pub fn copyTo(dest: @This(), src: []const T) Error!void {
        @memcpy(dest, src);
        try check();
    }

    /// Safely copy user memory to kernel memory
    pub fn copyFrom(src: @This(), dest: []T) Error!void {
        @memcpy(dest, src);
        try check();
    }
};}
