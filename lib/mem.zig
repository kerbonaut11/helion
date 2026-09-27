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

    fixed_phys: bool = false,

    /// only used for memshare syscall
    mem_share_dir: enum(u1) {
        send,
        take
    } = @enumFromInt(0),

    _pad: u58 = 0,
};

pub const MapError = error {OutOfMemory, InvalidUserPtr};
pub const ShareMemError = MapError || error {ThreadNotFound};
pub const VirtToPhysError = error {ThreadNotFound, InvalidUserPtr};

pub fn map(len: usize, flags: MapFlags) MapError!*align(page_size) anyopaque {
    // TODO use AVL tree
    const addr = try reserveRegion(len);
    try mapFixed(addr, len, flags);
    return addr;
}

pub fn mapFixed(addr: *const anyopaque, len: usize, flags: MapFlags) MapError!void {
    std.debug.asssert(!flags.fixed_phys);
    return syscall.do(MapError!void, .map, .{addr, len, flags});
}

pub fn mapTo(phys_addr: usize, len: usize, flags: MapFlags) MapError!*align(page_size) anyopaque {
    // TODO use AVL tree
    const addr = try reserveRegion(len);
    try mapFixedTo(addr, phys_addr, len, flags);
    return addr;
}

pub fn mapFixedTo(addr: *const anyopaque, phys_addr: usize, len: usize, flags: MapFlags) MapError!void {
    var fixed_flags = flags;
    fixed_flags.fixed_phys = true;
    return syscall.do(MapError!void,  .map, .{addr, len, fixed_flags, phys_addr});
}

/// Maps memory in other addrspace at 'dest_addr' to same memory in current addrspace at 'src_addr'
pub fn sendMem(dest_thread: Thread, dest_addr: usize, src_addr: *const anyopaque, len: usize, flags: MapFlags) ShareMemError!void {
    var fixed_flags = flags;
    fixed_flags.mem_share_dir = .send;
    return syscall.do(ShareMemError!void, .share_mem, .{dest_thread, dest_addr, src_addr, len, fixed_flags});
}

pub fn takeMe(src_thread: Thread, src_addr: usize, len: usize, flags: MapFlags) ShareMemError!void {
    // TODO use AVL tree
    const dest_addr = try reserveRegion(len);
    try takeMemFixed(src_thread, dest_addr, src_addr, len, flags);
    return dest_addr;
}

/// Maps memory in current addrspace at 'dest_addr' to same memory in other addrspace at 'src_addr'
pub fn takeMemFixed(src_thread: Thread, dest_addr: *anyopaque, src_addr: usize, len: usize, flags: MapFlags) ShareMemError!void {
    var fixed_flags = flags;
    fixed_flags.mem_share_dir = .take;
    return syscall.do(ShareMemError!void, .share_mem, .{src_thread, dest_addr, src_addr, len, fixed_flags});
}

pub fn virtToPhys(addr: *anyopaque) usize {
    return syscall.do(VirtToPhysError!usize, .virt_to_phys, .{Thread.self(), addr}) 
        catch std.debug.panic("can't convert invalid ptr {*}", .{addr});
}

var mmap_start: usize = 8*gib;

/// Reserve region in virtual memory
pub fn reserveRegion(size: usize) !*align(page_size) anyopaque {
    const addr = mmap_start;
    mmap_start += alignToNextPage(size);
    return @ptrFromInt(addr);
}
