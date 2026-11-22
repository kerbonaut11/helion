const std = @import("std");
const kernel = @import("kernel");
const Mutex = kernel.sync.Mutex;
const Atomic = kernel.sync.Atomic;
const gpa = kernel.gpa;
const Cpu = kernel.Cpu;
const mem = kernel.mem;
const Order = kernel.mem.page.Order;
const Region = kernel.mem.Region;
const PhysAddr = kernel.mem.PhysAddr;
const Cache = kernel.mem.Cache;
const AddrSpace = kernel.mem.AddrSpace;
const Frame = @This();

const Mapping = union {
    area: *AddrSpace.Area,
    cache: *Cache,
};

io_lock: Mutex = .{},
flags: packed struct(u64) {
    order: Order,
    is_anonymous: bool,
    dirty: bool = false,
    /// In LRU batch of a cpu
    in_local_lru: bool = false,
    _pad: u5 = 0,
    pfn: u52,
},

/// Page offset in mapping
offset: usize,
/// Object containing page
mapping: Mapping,

lru_node: std.DoublyLinkedList.Node = .{},

pub fn initFile(cache: *Cache, offset: usize, ord: Order) !*Frame {
    return init(.{.cache = cache}, false, offset, ord);
}

pub fn initAnonymous(area: *AddrSpace.Area, offset: usize, ord: Order) !*Frame {
    return init(.{.area = area}, true, offset, ord);
}

fn init(mapping: Mapping, is_anonymous: bool, offset: usize, ord: Order) !*Frame {
    const frame = try gpa.create(Frame);
    const desc = try mem.page.allocator.alloc(ord);

    frame.* =  .{
        .flags = .{
            .order = ord,
            .is_anonymous = is_anonymous,
            .pfn = @truncate(desc.pfn()),
        },
        .offset = offset,
        .mapping = mapping,
    };

    return frame;
}

pub inline fn pfn(frame: *const Frame) usize {
    return frame.flags.pfn;
}

pub inline fn physAddr(frame: *const Frame) PhysAddr {
    return frame.flags.pfn * mem.page_size;
}

pub inline fn order(frame: *const Frame) Order {
    return frame.flags.order;
}

/// Size in bytes
pub inline fn byteSize(frame: *const Frame) usize {
    return pageSize(frame) * mem.page_size;
}

/// Size in number of pages
pub inline fn pageSize(frame: *const Frame) usize {
    return @as(usize, 1) << frame.order();
}

pub inline fn asBytes(frame: *const Frame) []u8 {
    return mem.physToPtr([*]u8, frame.physAddr())[0..frame.byteSize()];
}

pub fn lruBatch(frame: *Frame) void {
    const cpu = Cpu.current();
    cpu.lru_head.prepend(&frame.lru_node);
    frame.flags.in_local_lru = true;
}
