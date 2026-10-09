//! Memory of user space threadess

const std = @import("std");
const kernel = @import("kernel");
const gpa = kernel.gpa;
const RefCount = kernel.RefCount;
const Mutex = kernel.sync.Mutex;
const Table = kernel.mem.paging.Table;
const paging = kernel.mem.paging;
const Thread = kernel.Thread;
const mem = kernel.mem;
const debug = kernel.debug;
const VirtAddr = kernel.mem.VirtAddr;
const PhysAddr = kernel.mem.PhysAddr;
const AddrSpace = @This();
const helion = @import("helion");

const Areas = kernel.AVLTree(Area, PhysAddr, Area.compare);

ref_count: RefCount = .{},
areas: Areas,
areas_list: std.DoublyLinkedList,
lock: Mutex = .{},
root_table: Table,

const user_start = mem.page_size;
const user_end = 0x100000000;

pub fn init() !*AddrSpace {
    const new_root = try Table.alloc();
    // copy kernel tables
    @memcpy(new_root.entries[Table.entry_count/2..], Table.getRoot().entries[Table.entry_count/2..]);

    const addr_space = try gpa.create(AddrSpace);
    addr_space.* = .{
        .root_table = new_root,
        .areas = .init(kernel.gpa),
        .areas_list = .{},
    };

    _ = try addr_space.addArea(null, .{
        .start = user_start,
        .end = user_end,
        .backing = .free,
        .flags = undefined,
    });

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
    defer dest_addr_space.lock.release();

    if (dest_addr_space != src_addr_space) src_addr_space.lock.aquire();
    defer if (dest_addr_space != src_addr_space) src_addr_space.lock.release();

    try paging.map.rawMirror(
        dest_addr_space.root_table, src_addr_space.root_table,
        dest_addr, src_addr, len, flags
    );
}

/// Convert virtual to physical address
/// addr can be unaligned
pub fn virtToPhys(addr_space: *AddrSpace, addr: usize) !mem.PhysAddr {
    debug.assert(!mem.isKernelAddr(addr));

    addr_space.lock.aquire();
    defer addr_space.lock.release();

    const paddr, _ = paging.virtToPhys(addr_space.root_table, addr) orelse return error.InvalidUserPtr;
    return paddr;
}

pub const Area = struct {
    const Backing = union(enum) {
        free,
        anonymous,
    };

    flags: paging.Flags,
    backing: Backing,

    start: VirtAddr,
    end: VirtAddr,

    list_node: std.DoublyLinkedList.Node = .{},

    pub fn next(area: *Area) ?*Area {
        return fromNode(area.list_node.next);
    }

    pub fn len(area: *Area) usize {
        return area.end - area.start;
    }

    fn fromNode(node: *std.DoublyLinkedList.Node) *Area {
        return @fieldParentPtr("list_node", node);
    }

    pub fn trimFront(area: *Area, new_start: VirtAddr) void {
        area.start = new_start;
    }

    pub fn trimBack(area: *Area, new_end: VirtAddr) void {
        area.end = new_end;
    }

    // splits and removes middle part of area
    pub fn split(low: *Area, addr_space: *AddrSpace, middle_start: VirtAddr, middle_end: VirtAddr) !void {
        const old_end = low.end;
        low.end = middle_start;
        
        const high = try addr_space.addArea(&low.list_node, .{
            .start = middle_end,
            .end = old_end,
            .flags = low.flags,
            .backing = low.backing,
        });

        _ = high;
    }

    fn compare(addr: VirtAddr, area: Area) std.math.Order {
        if (addr < area.start) return .lt;
        if (addr >= area.end) return .gt;
        return .eq;
    }

    // actualy map this to something
    pub fn populate(area: *Area, addr_space: *AddrSpace) !void {
        switch (area.backing) {
            .free => unreachable,
            .anonymous => {
                try paging.rawMap(addr_space.root_table, area.start, area.len(), area.flags);
            }
        }
    }
};

pub fn addArea(addr_space: *AddrSpace, prev_node: ?*std.DoublyLinkedList.Node, area: Area) !*Area {
    const node = try addr_space.areas.insert(area, area.start);
    if (prev_node) |n| {
        addr_space.areas_list.insertAfter(n, &node.val.list_node);
    } else {
        addr_space.areas_list.append(&node.val.list_node);
    }

    return &node.val;
} 

pub fn unmap(addr_space: *AddrSpace, start: VirtAddr, end: usize) !?*std.DoublyLinkedList.Node {
    const area = addr_space.areas.find(start) orelse @panic("todo");

    if (start == area.start) {
        if (end >= area.end) {
            @panic("todo: delete mapping");
        } else {
            area.trimFront(end);
            return area.list_node.prev;
        }
    } else {
        if (end >= area.end) {
            area.trimBack(start);
            @panic("todo: iterate");
            //return &area.list_node;
        } else {
            try area.split(addr_space, start, end);
            return &area.list_node;
        }
    }
}

pub fn mapFixed(addr_space: *AddrSpace, start: VirtAddr, end: VirtAddr, backing: Area.Backing, flags: paging.Flags) !void {
    addr_space.lock.aquire();
    defer addr_space.lock.release();

    const prev_node = try addr_space.unmap(start, end);
    const area = try addr_space.addArea(prev_node, .{
        .start = start,
        .end = end,
        .flags = flags,
        .backing = backing
    });

    try area.populate(addr_space);
    addr_space.dump();
}

pub fn map2(addr_space: *AddrSpace, size: VirtAddr, backing: Area.Backing, flags: paging.Flags) !VirtAddr {
    const free_area = try addr_space.findFreeArea(size);
    const start = free_area.start;

    const alloc = try addr_space.addArea(&free_area.list_node, .{
        .start = start,
        .end = start + size,
        .backing = backing,
        .flags = flags,
    });
    try alloc.populate(addr_space);

    return start;
}

fn findFreeArea(addr_space: *AddrSpace, size: VirtAddr) !*Area {
    var node = addr_space.areas_list.first;
    while (node) |n| {
        defer node = n.next;
        const area = Area.fromNode(n);
        if (area.backing != .free) continue;
        if (area.len() >= size) return area;
    }

    return error.OutOfMemory;
}

fn dump(addr_space: *AddrSpace) void {
    var node = addr_space.areas_list.first;
    while (node) |n| {
        const area = Area.fromNode(n);
        std.log.debug("{x}:{x} {}", .{area.start, area.end, area.backing});
        node = n.next;
    }
}
