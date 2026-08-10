//! Memory of user space process

const std = @import("std");
const kernel = @import("kernel");
const gpa = kernel.gpa;
const RefCount = kernel.RefCount;
const Mutex = kernel.sync.Mutex;
const Table = kernel.mem.paging.Table;
const paging = kernel.mem.paging;
const mem = kernel.mem;
const debug = kernel.debug;
const VirtAddr = kernel.mem.VirtAddr;
const PhysAddr = kernel.mem.PhysAddr;
const AddrSpace = @This();

ref_count: RefCount = .{},
lock: Mutex = .{},
root_table: Table,

pub fn init() !*AddrSpace {
    const new_root = try Table.alloc();
    // copy kernel tables
    @memcpy(new_root.entries[Table.entry_count/2..], Table.getRoot().entries[Table.entry_count/2..]);

    const alloc = try gpa.create(AddrSpace);
    alloc.* = .{
        .root_table = new_root,
    };
    return alloc;
}

pub const addRef = RefCount.addRefFn(AddrSpace);
pub const releaseRef = RefCount.releaseRefFn(AddrSpace);

pub fn makeCurrent(addr_space: *AddrSpace) void {
    addr_space.root_table.makeRoot();
}

/// Map user space memory to allocated pages
pub fn map(addr_space: *AddrSpace, virt_addr: VirtAddr, len: usize, flags: paging.Flags) !void {
    debug.assert(flags.user);
    debug.assert(!mem.isKernelAddr(virt_addr));

    addr_space.lock.aquire();
    defer addr_space.lock.release();

    try paging.map.rawMap(virt_addr, len, flags);
}

/// Map user space memory to fixed physical address
pub fn mapTo(addr_space: *AddrSpace, virt_addr: VirtAddr, phys_addr: PhysAddr, len: usize, flags: paging.Flags) !void {
    debug.assert(flags.user);
    debug.assert(!mem.isKernelAddr(virt_addr));

    addr_space.lock.aquire();
    defer addr_space.lock.release();

    try paging.map.rawMapTo(virt_addr, phys_addr, len, flags);
}
