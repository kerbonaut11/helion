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
const Frame = kernel.mem.Frame;
const File = kernel.fs.File;
const debug = kernel.debug;
const VirtAddr = kernel.mem.VirtAddr;
const PhysAddr = kernel.mem.PhysAddr;
const AddrSpace = @This();
const helion = std.os.helion;

const Areas = kernel.AVLTree(Area, PhysAddr, Area.compare);

ref_count: RefCount = .{},
areas: Areas,
areas_list: std.DoublyLinkedList = .{},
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
    };

    _ = try addr_space.addArea(null, .{
        .start = user_start,
        .end = user_end,
        .backing = .free,
        .flags = .none,
    });

    return addr_space;
}

/// Get empty address space for kernel
pub fn getKernel() *AddrSpace {
    const s = struct {
        var lock: Mutex = .{};
        var init: bool = false;
        var addr_space: AddrSpace = undefined;
    };

    s.lock.aquire();
    defer s.lock.release();

    if (!s.init) {
        s.addr_space = .{
            .root_table = Table.getRoot(),
            .areas = .init(std.mem.Allocator.failing),
        };
    }

    return &s.addr_space;
}

pub const addRef = RefCount.addRefFn(AddrSpace);
pub const releaseRef = RefCount.releaseRefFn(AddrSpace);

pub fn makeCurrent(addr_space: *AddrSpace) void {
    addr_space.root_table.makeRoot();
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

/// Part of user virtual memory
/// Free areas cover the whole of user memory and are always merged when possible
pub const Area = struct {
    const Backing = union(enum) {
        free,
        anonymous,
        file: struct {
            file: *File,
            /// Offset in pages into file
            offset: usize,
        },
        /// Mapping to some physical pages
        io,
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

    /// Splits area in the middle. returns low and high; null if 0 size
    pub fn split(area: *Area, addr_space: *AddrSpace, addr: VirtAddr) !struct{?*Area, ?*Area} {
        if (addr == area.start) return .{null, area};
        if (addr == area.end) return .{area, null};
        
        const old_end = area.end;
        area.end = addr;

        const high = try addr_space.addArea(&area.list_node, .{
            .flags = area.flags,
            .backing = area.backing,
            .start = addr,
            .end = old_end,
        });

        return .{area, high};
    }

    pub fn contains(area: Area, addr: VirtAddr) bool {
        return compare(addr, area) == .eq;
    }

    fn compare(addr: VirtAddr, area: Area) std.math.Order {
        if (addr < area.start) return .lt;
        if (addr >= area.end) return .gt;
        return .eq;
    }

    // actualy map this to something
    pub fn populatePage(area: *Area, addr_space: *AddrSpace, addr: usize) !void {
        const offset: usize = mem.divCeil(addr - area.start, mem.page_size);

        switch (area.backing) {
            .free => unreachable,

            .anonymous => {
                const frame = try Frame.initAnonymous(area, offset, 0);

                try paging.rawMapTo(
                    addr_space.root_table,
                    area.start + offset*mem.page_size,
                    frame.physAddr(),
                    frame.byteSize(),
                    area.flags,
                );
            },

            .file => |backing| {
                const frame, const frame_offset = try backing.file.cache.get(backing.offset + offset, area.flags.write);

                try paging.rawMapTo(
                    addr_space.root_table,
                    area.start + offset*mem.page_size,
                    frame.physAddr() + frame_offset,
                    @min(frame.byteSize() - frame_offset, area.end - addr),
                    area.flags,
                );
            },

            .io => unreachable, // IO mapping should be fully mapped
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

pub const MmapArgs = struct {
    flags: helion.MapFlags,
    backing: Area.Backing,

    addr: VirtAddr,
    size: VirtAddr,

    fn pageFlags(args: MmapArgs) paging.Flags {
        return paging.Flags.formMapFlags(args.flags);
    }
};

/// addr and size must be valid user space addresses
/// size may not be zero
pub fn mmap(addr_space: *AddrSpace, args: MmapArgs) !VirtAddr {
    var area = if (args.flags.fixed) 
        try addr_space.getFreeAreaFixed(args.addr, args.size)
    else
        try addr_space.getFreeArea(args.addr, args.size);

    const start = if (args.flags.fixed) args.addr else area.start;
    const end = start + args.size;

    area = (try area.split(addr_space, start))[1].?;
    area = (try area.split(addr_space, end))[0].?;

    area.flags = args.pageFlags();
    area.backing = args.backing;

    return start;
}

pub fn ioMapPages(addr_space: *AddrSpace, pages: []const PhysAddr, write: bool) !VirtAddr {
    const args = MmapArgs{
        .backing = .io,
        .addr = 0,
        .size = pages.len * mem.page_size,
        .flags = .{
            .write = write,
            .no_cache = true,
        },
    };

    const addr = try addr_space.mmap(args);

    for (pages, 0..) |page, i| {
        try paging.rawMapTo(addr_space.root_table, addr + i*mem.page_size, page, mem.page_size, paging.Flags.formMapFlags(args.flags));
    }

    return addr;
}


fn getFreeArea(addr_space: *AddrSpace, hint: VirtAddr, size: VirtAddr) !*Area {
    _ = hint;
    var node = addr_space.areas_list.first;

    while (node) |n| {
        defer node = n.next;
        const area = Area.fromNode(n);
        if (area.backing != .free) continue;
        if (area.len() >= size) return area;
    }

    return error.OutOfMemory;
}

fn getFreeAreaFixed(addr_space: *AddrSpace, addr: VirtAddr, size: VirtAddr) !*Area {
    const area = addr_space.areas.find(addr) orelse return error.InvalidUserPtr;

    if (area.backing != .free or !area.contains(addr+size)) return error.AlreadyInUse;

    return area;
}

pub fn dump(addr_space: *AddrSpace) void {
    var node = addr_space.areas_list.first;
    while (node) |n| {
        const area = Area.fromNode(n);
        std.log.debug("{x}:{x} {}", .{area.start, area.end, area.backing});
        node = n.next;
    }
}
