//! General purpose heap allocator

const std = @import("std");
const Allocator = std.mem.Allocator;
const kernel = @import("kernel");
const mem = kernel.mem;
const VirtAddr = kernel.mem.VirtAddr;

const max_align = 8;

const num_size_classes = @bitSizeOf(usize)-4;
var size_class_heads: [num_size_classes]*Header = undefined;
var size_class_ends: [num_size_classes]usize = undefined;

const heap_start: mem.VirtAddr = 0xffff8200_00000000;

const Header = packed struct(u64) {
    /// Magic value to track if free and detect errors
    state: enum(u32) {
        terminator = 0x61f312ad,
        free = 0x22046315,
        used = 0xd02f7bd8,
        _,
    },
    size: u32,

    /// Marks end of linked list
    pub const terminator = Header {
        .state = .terminator,
        .size = 0,
    };

    pub fn next(header: *Header) *Header {
        return @ptrFromInt(@intFromPtr(header) + @sizeOf(Header) + header.size);
    }

    pub fn data(header: *Header) [*]u8 {
        return @as([*]u8, @ptrCast(header)) + @sizeOf(Header);
    }
};

pub fn init() !void {
    for (&size_class_ends, &size_class_heads, 0..) |*end, *head, i| {
        const addr = heap_start + i*mem.gib;
        try mem.kernelMap(addr, mem.page_size, .{});
        end.* = addr + mem.page_size;
        head.* = @ptrFromInt(addr);
        head.*.* = .terminator;
    }
}

pub const allocator = Allocator {
    .vtable = &.{
        .alloc = alloc,
        .free = free,
        .resize = Allocator.noResize,
        .remap = Allocator.noRemap,
    },
    .ptr = undefined,
};

fn sizeClass(size: usize) usize {
    return (std.math.log2_int(usize, size) -| 4) / 2;
}

fn alloc(_: *anyopaque, len: usize, alignment: std.mem.Alignment, ret_addr: usize) ?[*]u8 {
    _ = ret_addr;
    std.debug.assert(alignment.toByteUnits() <= max_align);

    const alloc_size = mem.alignUp(len, max_align);
    const size_class = sizeClass(alloc_size);

    var current: *Header = size_class_heads[size_class];

    while (current.state != .terminator) {
        if (current.state == .free and current.size >= alloc_size) {
            current.state = .used;
            return current.data();
        }

        current = current.next();
    }

    // include size for new terminator header
    const end_ptr = @intFromPtr(current) + 2*@sizeOf(Header) + alloc_size; 
    growSizeClass(end_ptr, size_class) catch return null;

    current.* = .{
        .size = @intCast(alloc_size),
        .state = .used,
    };
    current.next().* = .terminator;

    return current.data();
}

fn free(_: *anyopaque, memory: []u8, alignment: std.mem.Alignment, ret_addr: usize) void {
    _ = alignment;

    const header: *Header = @ptrCast(@alignCast(memory.ptr - @sizeOf(Header)));

    if (header.state != .used or header.size < memory.len) {
        const cause = if (header.state == .free) "double" else "invalid";
         std.debug.panicExtra(null, "{s} free of {x} at {x}", .{cause, @intFromPtr(memory.ptr), ret_addr});
    }

    header.state = .free;
}

/// Expand memory for a size class
fn growSizeClass(new_ptr: usize, size_class: usize) !void {
    if (new_ptr < size_class_ends[size_class]) return;

    const new_end = mem.alignUp(new_ptr, mem.page_size);

    try mem.kernelMap(size_class_ends[size_class], new_end-size_class_ends[size_class], .{});
    size_class_ends[size_class] = new_end;
}

fn splitRegion(header: *Header, new_size: usize) void {
    _ = header;
    _ = new_size;
} 
