const std = @import("std");
const kernel = @import("kernel");
const mem = kernel.mem;
const debug = kernel.debug;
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

    pub fn init(addr: PhysAddr, size: usize) Region {
        debug.assertAligned(addr, mem.huge_page_size);
        debug.assertAligned(size, mem.huge_page_size);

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
pub fn addRegion(region: Region) void {
    if (regions.len == max_regions) return;

    regions.ptr = &regions_buf;
    regions.len += 1;
    regions[regions.len-1] = region;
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
