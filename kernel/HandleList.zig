//! List of pointers indexed by user space handles

const std = @import("std");
const kernel = @import("kernel");
const gpa = kernel.gpa;

pub fn HandleList(comptime T: type, comptime Handle: type) type { return struct {
    pub const empty = @This(){.inner = .empty};

    inner: std.ArrayList(?*T),

    pub fn getPtr(list: @This(), handle: Handle) ?*?*T {
        const raw_handle: i32 = @intFromEnum(handle);
        if (raw_handle < 0 or raw_handle > list.inner.items.len) return null;
        return &list.inner.items[@intCast(raw_handle)];
    }

    pub fn get(list: @This(), handle: Handle) ?*T {
        const ptr = list.getPtr(handle) orelse return null;
        return ptr.*;
    }

    /// Returns old value or null if handle is out of bounds
    pub fn set(list: @This(), handle: Handle, new: ?*T) ??*T {
        const ptr = list.getPtr(handle) orelse return null;
        const prev = ptr.*;
        ptr.* = new;
        return prev;
    }

    pub fn alloc(list: *@This(), val: *T) !Handle {
        for (list.inner.items, 0..) |*item, i| {
            if (item.* == null) {
                item.* = val;
                return @enumFromInt(i);
            }
        }

        try list.inner.append(gpa, val);
        return @enumFromInt(list.inner.items.len-1);
    }
};}
