//! Memory of user space process

const std = @import("std");
const kernel = @import("kernel");
const gpa = kernel.gpa;
const RefCount = kernel.RefCount;
const Mutex = kernel.sync.Mutex;
const Table = kernel.mem.paging.Table;
const paging = kernel.mem.paging;
const File = kernel.fs.File;
const mem = kernel.mem;
const debug = kernel.debug;
const VirtAddr = kernel.mem.VirtAddr;
const PhysAddr = kernel.mem.PhysAddr;
const AddrSpace = @This();
const usrlib = @import("usrlib");

pub const Mappings = kernel.AVLTree(Mapping, VirtAddr, Mapping.compare);

pub const Mapping = struct {
    /// Source used to create backing
    pub const Source = union(enum) {
        /// Map is physically contigous starting at specfied address
        fixed_addr: PhysAddr,
        /// Map to newly alloced pages, mapping is not physically contigous
        alloc,
        /// Mapping backed by file at offset, owning refrence
        file: struct{*File, u64},
    };

    /// What is mapped/what mapping points to
    pub const Backing = union(enum) {
        owned,
        /// No owned contigous physical memory
        fixed_phys: PhysAddr,
    };

    /// Page-aligned beginnig of mapping.
    /// The Binary Tree is order by this field.
    addr: VirtAddr,
    len: usize,
    flags: paging.Flags,
    backing: Backing,

    pub fn init(addr_space: *AddrSpace, addr: VirtAddr, len: usize, source: Source, flags: paging.Flags) !Mapping {
        const backing: Backing = switch (source) {
            .fixed_addr => |paddr| blk: {
                try addr_space.rawMapTo(addr, paddr, len, flags);
                break :blk .{.fixed_phys = paddr};
            },
            .alloc => blk: {
                try addr_space.rawMap(addr, len, flags);
                break :blk Backing.owned;
            },
            .file => |src| blk: {
                const file, const offset = src;
                break :blk try file.map(addr_space, addr, len, offset, flags);
            } 
        };

        return .{.addr = addr, .len = len, .flags = flags, .backing = backing};
    }

    pub fn end(mapping: Mapping) VirtAddr {
        return mapping.addr + mapping.len;
    }

    /// Is address in region
    pub fn contains(mapping: Mapping, addr: VirtAddr) bool {
        return addr >= mapping.addr and addr < mapping.end();
    }

    pub fn compare(addr: VirtAddr, mapping: Mapping) std.math.Order {
        if (mapping.contains(addr)) return .eq;
        return if (addr > mapping.addr) .gt else .lt;
    }
};

const FreeSpan = struct {
    addr: VirtAddr, 
    len: usize,

    fn compare(addr: VirtAddr, span: FreeSpan) std.math.Order {
        if (addr >= span.addr and addr < span.addr+span.len) return .eq;
        return if (addr > span.addr) .gt else .lt;
    }

    /// Slit at addr, lows end is addr, high starts at addr
    pub fn split(span: FreeSpan, addr: usize) struct{FreeSpan, FreeSpan} {
        const high = FreeSpan {
            .addr = addr,
            .len = span.addr+span.len - addr
        };

        const low = FreeSpan {
            .addr = span.addr,
            .len = addr-span.addr,
        };

        return .{low, high};
    }
};

var by_id_lock = Mutex{};
var by_id = kernel.HandleList(AddrSpace, Id).empty;

const FreeSpans = kernel.AVLTree(FreeSpan, VirtAddr, FreeSpan.compare);

ref_count: RefCount = .{},
lock: Mutex = .{},
id: Id,
root_table: Table,
mappings: Mappings,
/// umapped addresses
free: FreeSpans,

const Id = usrlib.AddressSpaceId;

pub fn byId(id: Id) !*AddrSpace {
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
        .mappings = .init(gpa),
        .free= .init(gpa),
    };

    // Free span over all of user memory
    _ = try addr_space.free.insert(.{.addr = mem.page_size, .len = mem.gib*512}, mem.page_size);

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

pub fn mmapFixed(addr_space: *AddrSpace, addr: VirtAddr, len: usize, source: Mapping.Source, flags: paging.Flags) !void {
    try addr_space.makeSpace(addr, len, false);

    const mapping = try Mapping.init(addr_space, addr, len, source, flags);
    _ = try addr_space.mappings.insert(mapping, addr);
}

pub fn mmap(addr_space: *AddrSpace, len: usize, source: Mapping.Source, flags: paging.Flags) !VirtAddr {
    addr_space.lock.aquire();
    defer addr_space.lock.release();

    const addr = try allocMapping(addr_space, len);
    const mapping = try Mapping.init(addr_space, addr, len, source, flags);
    _ = try addr_space.mappings.insert(mapping, addr);

    return addr;
}


/// Remove free spans and unmap overlapping mappigns if 'no_replace' is not set
fn makeSpace(addr_space: *AddrSpace, addr: VirtAddr, len: usize, no_replace: bool) !void {
    if (len == 0) return;

    if (addr_space.free.find(addr)) |free| {
        const low, const mid_high = free.split(addr);
        const middle, const high = mid_high.split(@min(addr+len, free.addr+free.len));

        if (low.len == 0 and high.len == 0) {
            addr_space.free.delete(FreeSpans.valPtrToNode(free));
        } else if (low.len != 0 and high.len != 0) {
            free.* = low;
            _ = try addr_space.free.insert(high, high.addr);
        } else if (low.len == 0) {
            free.* = high;
        } else {
            free.* = low;
        }

        return addr_space.makeSpace(addr+middle.len, len-middle.len, no_replace);
    }

    @panic("todo replace mapping");
}

/// Search for free span for mmap, returns address
fn allocMapping(addr_space: *AddrSpace, len: usize) !VirtAddr {
    const root = addr_space.free.root orelse return error.OutOfMemory;
    return allocMappingRec(&addr_space.free, root, len) orelse error.OutOfMemory;
}

fn allocMappingRec(free: *FreeSpans, node: *FreeSpans.Node, len: usize) ?usize {
    if (node.val.len >= len) {
        const addr = node.val.addr;
        node.val.addr += len;
        node.val.len -= len;
        if (node.val.len == 0) free.delete(node);
        return addr;
    }

    for (node.children.values) |child_maybe| if (child_maybe) |child| {
        if (allocMappingRec(free, child, len)) |addr| return addr;
    };

    return null;
}

/// Raw map using root table of addr_space
/// Lock is required
/// Mappings is not affected
pub fn rawMapTo(addr_space: *AddrSpace, virt_addr: VirtAddr, phys_addr: PhysAddr, len: usize, flags: paging.Flags) !void {
    debug.assert(!mem.isKernelAddr(virt_addr));
    debug.assert(flags.user);

    try mem.paging.rawMapTo(addr_space.root_table, virt_addr, phys_addr, len, flags);
}

/// See 'rawMapTo'
pub fn rawMap(addr_space: *AddrSpace, virt_addr: VirtAddr, len: usize, flags: paging.Flags) !void {
    debug.assert(!mem.isKernelAddr(virt_addr));
    debug.assert(flags.user);

    try mem.paging.rawMap(addr_space.root_table, virt_addr, len, flags);
}

