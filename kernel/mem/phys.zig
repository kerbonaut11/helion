const std = @import("std");
const kernel = @import("kernel");
const mem = kernel.mem;
const debug = kernel.debug;
const dtb = kernel.dtb;
const Mutex = kernel.sync.Mutex;
const PhysAddr = kernel.mem.PhysAddr;

const max_regions = 64;
var regions_buf: [max_regions]Region = undefined;
var regions: []Region = &.{};

/// Usable region of physical memory
/// size and length are huge-page-aligned
pub const Region = struct {
    lock: Mutex = .{},
    free_pages: std.DynamicBitSetUnmanaged,

    addr: PhysAddr,
    size: usize,

    pub fn init(unaligned_addr: PhysAddr, unaligned_size: usize) Region {
        const addr = mem.alignUp(unaligned_addr, mem.huge_page_size);
        const end = mem.alignDown(unaligned_addr+unaligned_size, mem.huge_page_size);
        const size = end-addr;

        const allocation_buf = mem.physToPtr([*]u8, addr)[0..size];
        var bump_allocator = std.heap.FixedBufferAllocator.init(allocation_buf);

        var free_pages = std.DynamicBitSetUnmanaged.initFull(bump_allocator.allocator(), size/mem.page_size) catch unreachable;

        const allocation_size = std.mem.alignForward(usize, bump_allocator.end_index, mem.page_size);
        for (0..(allocation_size/mem.page_size)) |i| {
            free_pages.unset(i);
        }

        return .{
            .free_pages = free_pages,
            .addr = addr,
            .size = size,
        };
    }

    /// Returns wether physical address is contained in region
    pub fn contains(region: *const Region, addr: PhysAddr) bool {
        return addr >= region.addr and addr < region.addr+region.size;
    }

    pub fn allocPage(region: *Region) ?PhysAddr {
        region.lock.aquire();
        defer region.lock.release();

        const idx = region.free_pages.toggleFirstSet() orelse return null;
        return region.addr + idx*mem.page_size;
    } 

    fn freePage(region: *Region, addr: PhysAddr) void {
        region.lock.aquire();
        defer region.lock.release();

        const idx = @divExact(addr - region.addr, mem.page_size);
        debug.assert(!region.free_pages.isSet(idx));
        region.free_pages.set(idx);
    } 
};


// Appends region to 'regions'
// only callable at init
pub fn addRegion(addr: PhysAddr, size: usize) void {
    if (regions.len == max_regions) return;

    std.log.info("free memory of size {Bi} at {x}", .{size, addr});

    regions.ptr = &regions_buf;
    regions.len += 1;
    regions[regions.len-1] = .init(addr, size);
}

pub fn allocPage() !PhysAddr {
    for (regions) |*region| {
        if (region.allocPage()) |addr| return addr;
    }

    return std.mem.Allocator.Error.OutOfMemory;
}

pub fn freePage(addr: PhysAddr) void {
    for (regions) |*region| {
        if (region.contains(addr)) {
            region.freePage(addr);
            return;
        }
    }

    unreachable;
}

/// Removes reserved memory from free_regions and adds it to regions
pub fn addDTBRegions(free_regions: *std.ArrayList(dtb.MemRegion), reserved_regions: *std.ArrayList(dtb.MemRegion)) !void {
    try reserved_regions.append(.failing, .{
        .start = mem.kernel_paddr,
        .end = mem.kernel_paddr + (mem.symbolAddr("kernel_end") - mem.symbolAddr("kernel_start")),
    });

    var i: usize = 0;
    while (i < free_regions.items.len) {
        defer i += 1;
        const free: *dtb.MemRegion = &free_regions.items[i];

        for (reserved_regions.items) |reserved| {
            if (reserved.start <= free.start) {
                free.start = @max(free.start, reserved.end);
            } else if (reserved.end >= free.end) {
                free.end = @min(free.end, reserved.start);
            } else {
                try free_regions.append(.failing, .{
                    .start = free.start,
                    .end = reserved.start
                });

                free.start = reserved.end;
            }

            free.start = @min(free.start, free.end);
        }

        addRegion(free.start, free.end-free.start);
    }
}
