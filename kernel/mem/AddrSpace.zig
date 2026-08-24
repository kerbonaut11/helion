//! Memory of user space threadess

const std = @import("std");
const kernel = @import("kernel");
const gpa = kernel.gpa;
const RefCount = kernel.RefCount;
const Mutex = kernel.sync.Mutex;
const Table = kernel.mem.paging.Table;
const paging = kernel.mem.paging;
const File = kernel.fs.File;
const Thread = kernel.Thread;
const mem = kernel.mem;
const debug = kernel.debug;
const VirtAddr = kernel.mem.VirtAddr;
const PhysAddr = kernel.mem.PhysAddr;
const AddrSpace = @This();
const usrlib = @import("usrlib");

var by_id_lock = Mutex{};
var by_id = kernel.HandleList(AddrSpace, Id).empty;

ref_count: RefCount = .{},
lock: Mutex = .{},
id: Id,
root_table: Table,

const Id = usrlib.AddressSpaceId;

pub fn byId(id: Id) !*AddrSpace {
    if (id == .self) return Thread.current().addr_space;
    by_id_lock.aquire();
    defer by_id_lock.release();
    return by_id.get(id) orelse return error.BadAddrspaceId; 
}

pub fn init() !*AddrSpace {
    const new_root = try Table.alloc();
    // copy kernel tables
    @memcpy(new_root.entries[Table.entry_count/2..], Table.getRoot().entries[Table.entry_count/2..]);

    const addr_space = try gpa.create(AddrSpace);

    by_id_lock.aquire();
    const id = try by_id.alloc(addr_space);
    by_id_lock.release();

    addr_space.* = .{
        .id = id,
        .root_table = new_root,
    };

    return addr_space;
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

    try paging.map.rawMap(addr_space.root_table, virt_addr, len, flags);
}

/// Map user space memory to fixed physical address
pub fn mapTo(addr_space: *AddrSpace, virt_addr: VirtAddr, phys_addr: PhysAddr, len: usize, flags: paging.Flags) !void {
    debug.assert(flags.user);
    debug.assert(!mem.isKernelAddr(virt_addr));

    addr_space.lock.aquire();
    defer addr_space.lock.release();

    try paging.map.rawMapTo(addr_space.root_table, virt_addr, phys_addr, len, flags);
}

/// Share user memory between to address spaces
pub fn shareMap(dest_addr_space: *AddrSpace, src_addr_space: *AddrSpace, dest_addr: VirtAddr, src_addr: VirtAddr, len: usize, flags: paging.Flags) !void {
    debug.assert(flags.user);
    debug.assert(!mem.isKernelAddr(src_addr));
    debug.assert(!mem.isKernelAddr(dest_addr));

    dest_addr_space.lock.aquire();
    src_addr_space.lock.aquire();
    defer dest_addr_space.lock.release();
    defer src_addr_space.lock.release();

    try paging.map.rawMirror(
        dest_addr_space.root_table, dest_addr_space.root_table,
        dest_addr, src_addr, len, flags
    );
}
