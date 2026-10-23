//! State of one physical page

const std = @import("std");
const kernel = @import("kernel");
const Mutex = kernel.sync.Mutex;
const Atomic = kernel.sync.Atomic;
const mem = kernel.mem;
const Region = kernel.mem.Region;
const PhysAddr = kernel.mem.PhysAddr;
const Page = @This();

/// Sparsely mapped array, indexed by pfn
pub var pages: [*]Page = @ptrFromInt(mem.page_array);

var lock: Mutex = .{};
var free_head: ?u32 = null;

/// When used holds number of refrences to the page
/// When free holds idx of next page in free-list of the same region
refcount_or_next: Atomic(u32),

pub const nil_idx = std.math.maxInt(u32);

pub fn initAllocator(free_regions: []const struct{start: usize, end: usize}) !void {
    var last_mapped_array_page: usize = 0;

    for (free_regions) |free_region| {
        var array_page = mem.alignToPage(@intFromPtr(&pages[free_region.start / mem.page_size]));
        const end_array_page = mem.alignToPage(@intFromPtr(&pages[free_region.end / mem.page_size]));

        while (array_page <= end_array_page) {
            if (last_mapped_array_page != array_page) {
                try mem.kernelMap(array_page, mem.page_size, .{});
                last_mapped_array_page = array_page;
            }

            array_page += mem.page_size;
        }
    }

    mem.alloc_early_pages = false;

    for (free_regions) |free_region| {
        const kernel_start_pfn = mem.kernel_paddr / mem.page_size;
        const kernel_end_pfn = (mem.kernel_paddr + mem.kernelSize()) / mem.page_size + mem.num_early_pages;

        for ((free_region.start / mem.page_size)..(free_region.end / mem.page_size)) |new_pfn| {
            if (new_pfn >= kernel_start_pfn and new_pfn <= kernel_end_pfn) continue;

            pages[new_pfn] = .initFree();
            freeListAdd(@intCast(new_pfn));
        }
    }

    var p1 = try Page.alloc();
    std.log.debug("{x}", .{p1.physAddr()});
}

pub fn initFree() Page {
    return .{
        .refcount_or_next = .init(0),
    };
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
        freeListAdd(page.pfn());
    }
}

pub fn pfn(page: *Page) usize {
    return @as([*]Page, @ptrCast(page)) - pages;
}

pub fn physAddr(page: *Page) PhysAddr {
    return page.pfn() * mem.page_size;
}

fn freeListAdd(page_idx: u32) void {
    pages[page_idx].refcount_or_next.raw = free_head orelse nil_idx;
    free_head = page_idx;
}

fn freeListPop() ?*Page {
    const head = free_head orelse return null;
    const page = &pages[head];

    free_head = page.refcount_or_next.raw;
    if (free_head == nil_idx) free_head = null;
    page.refcount_or_next.raw = 1;

    return page;
}

pub fn alloc() !*Page {
    lock.aquire();
    defer lock.release();

    return freeListPop() orelse error.OutOfMemory;
} 

pub fn free(page: *Page) void {
    lock.aquire();
    defer lock.release();

    freeListAdd(page.physAddr() / mem.page_size);
} 
