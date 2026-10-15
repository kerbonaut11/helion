const std = @import("std");
const kernel = @import("kernel");
const mem = kernel.mem;
const debug = kernel.debug;
const dtb = kernel.dtb;
const Mutex = kernel.sync.Mutex;
const PhysAddr = kernel.mem.PhysAddr;
const Page = kernel.mem.Page;

const max_regions = 64;
var regions_buf: [max_regions]Region = undefined;
pub var regions: []Region = &.{};

/// Usable region of physical memory
/// size and length are huge-page-aligned
pub const Region = struct {
    pub const Idx = u8;

    lock: Mutex = .{},

    addr: PhysAddr,
    size: usize,

    /// index of first free page
    free_head: ?u32,
    pages: []Page,

    pub fn init(unaligned_addr: PhysAddr, unaligned_size: usize, idx: Region.Idx) Region {
        const addr = mem.alignUp(unaligned_addr, mem.huge_page_size);
        const end = mem.alignDown(unaligned_addr+unaligned_size, mem.huge_page_size);
        const size = end-addr;

        const pages = mem.physToPtr([*]Page, addr)[0..size/mem.page_size];
        const allocation_pages = mem.alignToNextPage(pages.len * @sizeOf(Page)) / mem.page_size;

        var region = Region {
            .addr = addr,
            .size = size,
            .free_head = null,
            .pages = pages,
        };

        for (pages[allocation_pages..], 0..) |*page, i| {
            page.* = .initFree(idx);
            region.freeListAdd(@intCast(i));
        } 

        return region;
    }

    /// Returns wether physical address is contained in region
    pub fn contains(region: *const Region, addr: PhysAddr) bool {
        return addr >= region.addr and addr < region.addr+region.size;
    }

    fn freeListAdd(region: *Region, page_idx: u32) void {
        if (region.free_head) |old_head| {
            region.pages[page_idx].refcount_or_next.raw = old_head;
            region.free_head = page_idx;
        } else {
            region.pages[page_idx].refcount_or_next.raw = Page.nil_idx;
            region.free_head = page_idx;
        }
    }

    fn freeListPop(region: *Region) ?*Page {
        const head = region.free_head orelse return null;
        const page = &region.pages[head];

        region.free_head = page.refcount_or_next.raw;
        if (region.free_head == Page.nil_idx) region.free_head = null;
        page.refcount_or_next.raw = 1;

        return page;
    }

    fn pageIdx(region: *Region, page: *Page) u32 {
        return @intCast(page - region.pages.ptr);
    }

    pub fn pageFromAddr(region: *Region, phys_addr: PhysAddr) *Page {
        const idx = @divExact(phys_addr - region.phys_addr, mem.page_size);
        return &region.pages[idx];
    }

    pub fn pageAddr(region: *Region, page: *Page) PhysAddr {
        return region.addr + (page - region.pages.ptr) * mem.page_size;
    }

    pub fn allocPage(region: *Region) ?*Page {
        region.lock.aquire();
        defer region.lock.release();

        return region.freeListPop();
    } 

    pub fn freePage(region: *Region, page: *Page) void {
        region.lock.aquire();
        defer region.lock.release();

        region.freeListAdd(region.pageIdx(page));
    } 
};


// Appends region to 'regions'
// only callable at init
pub fn addRegion(addr: PhysAddr, size: usize) void {
    if (regions.len == max_regions) return;

    std.log.info("free memory of size {Bi} at {x}", .{size, addr});

    regions.ptr = &regions_buf;
    regions.len += 1;
    regions[regions.len-1] = .init(addr, size, @intCast(regions.len-1));
}

pub fn allocPage() !PhysAddr {
    return (try Page.alloc()).physAddr();
}

pub fn freePage() !PhysAddr {
    return Page.fromPhys();
}

const DtbRegion = struct {
    start: usize,
    end: usize,
};

/// Removes reserved memory from free_regions and adds it to regions
pub fn addDTBRegions() !void {
    var free_regions_buf: [64]DtbRegion = undefined;
    var free_regions = std.ArrayList(DtbRegion).initBuffer(&free_regions_buf);

    var root_nodes = dtb.root.iterChildren();
    while (root_nodes.next()) |n| {
        if (n.data != .free_mem) continue;

        for (n.data.free_mem.reg) |reg| {
            try free_regions.appendBounded(.{
                .start = reg.addr,
                .end = reg.addr + reg.size,
            });
        }
    }

    var reserved_regions_buf: [64]DtbRegion = undefined;
    var reserved_regions = std.ArrayList(DtbRegion).initBuffer(&reserved_regions_buf);

    var reserved_mem_it = (dtb.root.getChild("reserved-memory") orelse return error.BadDTB).iterChildren();
    while (reserved_mem_it.next()) |n| {
        for (n.data.reserved_mem.reg) |reg| {
            try reserved_regions.appendBounded(.{
                .start = reg.addr,
                .end = reg.addr + reg.size,
            });
        }
    }

    try reserved_regions.append(.failing, .{
        .start = mem.kernel_paddr,
        .end = mem.kernel_paddr + mem.imageSize(),
    });

    var i: usize = 0;
    while (i < free_regions.items.len) {
        defer i += 1;
        const free: *DtbRegion = &free_regions.items[i];

        for (reserved_regions.items) |reserved| {
            if (reserved.start <= free.start) {
                free.start = @max(free.start, reserved.end);
            } else if (reserved.end >= free.end) {
                free.end = @min(free.end, reserved.start);
            } else {
                try free_regions.appendBounded(.{
                    .start = free.start,
                    .end = reserved.start
                });

                free.start = reserved.end;
            }

            free.start = @min(free.start, free.end);
        }

        if (free.start != free.end) addRegion(free.start, free.end-free.start);
    }
}
