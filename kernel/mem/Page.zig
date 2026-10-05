//! State of one physical page

const std = @import("std");
const kernel = @import("kernel");
const Atomic = kernel.sync.Atomic;
const mem = kernel.mem;
const Region = kernel.mem.Region;
const PhysAddr = kernel.mem.PhysAddr;
const Page = @This();

region_idx: Region.Idx,

/// When used holds number of refrences to the page
/// When free holds idx of next page in free-list of the same region
refcount_or_next: Atomic(u32),

pub const nil_idx = std.math.maxInt(u32);

pub fn initFree(region_idx: Region.Idx) Page {
    return .{
        .region_idx = region_idx,
        .refcount_or_next = .init(0),
    };
}

pub fn alloc() !*Page {
    for (mem.phys.regions) |*r| {
        if (r.allocPage()) |page| return page;
    }

    return std.mem.Allocator.Error.OutOfMemory;
}

pub fn fromPhys(addr: usize) *Page {
    for (mem.phys.regions) |*r| {
        if (r.contains(addr)) return r.pageFromAddr(addr);
    }

    unreachable;
}

pub fn addRef(page: *Page) *Page {
    page.refcount_or_next.fetchAdd(1, .monotonic);
    return page;
}

pub fn releaseRef(page: *Page) void {
    if (page.refcount_or_next.fetchSub(1, .monotonic) == 0) {
        page.region().freePage(page);
    }
}

pub fn physAddr(page: *Page) PhysAddr {
    return page.region().pageAddr(page);
}

pub fn region(page: *Page) *Region {
    return &mem.phys.regions[page.region_idx];
}
