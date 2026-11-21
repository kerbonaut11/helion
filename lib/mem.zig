const std = @import("helion");
const syscall = std.syscall;
const Thread = std.Thread;

const std_mem = @import("std").mem;
pub const eql = std_mem.eql;
pub const asBytes = std_mem.asBytes;
pub const indexOfScalar = std_mem.indexOfScalar;
pub const splitScalar = std_mem.splitScalar;
pub const zeroes = std_mem.zeroes;
pub const reverseIterator = std_mem.reverseIterator;
pub const Alignment = std_mem.Alignment;
pub const Allocator = std_mem.Allocator;

pub fn alignUp(addr: usize, @"align": usize) usize {
    return std_mem.alignForward(usize, addr, @"align");
}

pub fn alignDown(addr: usize, @"align": usize) usize {
    return std_mem.alignBackward(usize, addr, @"align");
}

pub fn alignToPage(addr: usize) usize {
    return std_mem.alignBackward(usize, addr, page_size);
}

pub fn alignToNextPage(addr: usize) usize {
    return std_mem.alignForward(usize, addr, page_size);
}

// Conver pointer to usize or return usize
pub fn addrToInt(x: anytype) usize {
    return if (@typeInfo(@TypeOf(x)) == .pointer) @intFromPtr(x) else x;
} 

pub fn isAligned(addr: anytype, @"align": usize) bool {
    return addrToInt(addr) % @"align" == 0;
}

pub fn isPageAligned(addr: anytype) bool {
    return isAligned(addr, page_size);
}

pub const kib = 1024;
pub const mib = 1024*kib;
pub const gib = 1024*mib;
pub const page_size = 0x1000;

/// Flags for mmap
pub const MapFlags = packed struct(usize) {
    read: bool = true,
    write: bool = true,
    exec: bool = false,
    /// For MMIO
    no_cache: bool = false,

    /// dont map to file
    anonymous: bool = true,

    fixed: bool = false,

    _pad: u58 = 0,
};

pub const MapError = error {OutOfMemory, InvalidUserPtr, InvalidParam};
pub const ShareError = MapError || error {ThreadNotFound};
pub const VirtToPhysError = error {ThreadNotFound, InvalidUserPtr};

pub fn mapAnon(len: usize, flags: MapFlags) MapError![]align(page_size)u8 {
    std.debug.assert(flags.anonymous);
    return mmap(null, len, flags);
}

pub fn mmap(addr: ?*anyopaque, len: usize, flags: MapFlags) MapError![]align(page_size)u8 {
    const res = try syscall.do(MapError![*]align(page_size)u8, .mmap, .{addr, len, flags});
    return res[0..len];
}
