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
pub var pages: [*]Data = @ptrFromInt(mem.page_array);

var lock: Mutex = .{};
var free_head: Page = .nil;

pub const Data = struct {
    ref_count: Atomic(u32) = .init(1),
    flags: Atomic(u32) = .init(0),
    state: union {
        allocated: void,
        free: struct{next: Page},
    },

    pub fn initFree() Data {
        return .{
            .state = .{.free = .{.next = .nil}}
        };
    }

    pub fn initAllocated() Data {
        return .{
            .state = .{.allocated = {}}
        };
    }
};

pfn: u32,

pub const nil = Page{.pfn = std.math.maxInt(u32)};

pub fn isNil(page: Page) bool {
    return page.pfn == nil.pfn;
}

pub fn getData(page: Page) *Data {
    return &pages[page.pfn];
}

pub fn addRef(page: Page) Page {
    _ = page.getData().ref_count.fetchAdd(1, .monotonic);
    return page;
}

pub fn releaseRef(page: Page) void {
    if (page.getData().ref_count.fetchSub(1, .monotonic) == 1) {
        free(page);
    }
}

pub fn fromPhys(addr: mem.PhysAddr) Page {
    return .{.pfn = @divExact(addr, mem.page_size)};
}

pub fn physAddr(page: Page) PhysAddr {
    return page.pfn * mem.page_size;
}

fn freeListAdd(page: Page) void {
    page.getData().state = .{.free = .{.next = free_head}};
    free_head = page;
}

fn freeListPop() ?Page {
    if (free_head.isNil()) return null;
    const page = free_head;
    free_head = page.getData().state.free.next;
    return page;
}

pub fn alloc() !Page {
    lock.aquire();
    defer lock.release();

    const page = freeListPop() orelse return error.OutOfMemory;
    page.getData().* = .initAllocated();
    return page;
} 

fn free(page: Page) void {
    lock.aquire();
    defer lock.release();

    page.getData().* = .initFree();

    freeListAdd(page);
} 


pub fn initAllocator() !void {
    var last_mapped_array_page: usize = 0;

    for (mem.regions.items) |free_region| {
        if (free_region.type != .free) continue;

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

    for (mem.regions.items) |free_region| {
        if (free_region.type != .free) continue;

        const kernel_start_pfn = mem.kernel_paddr / mem.page_size;
        const kernel_end_pfn = (mem.kernel_paddr + mem.kernelSize()) / mem.page_size + mem.num_early_pages;

        for ((free_region.start / mem.page_size)..(free_region.end / mem.page_size)) |new_pfn| {
            if (new_pfn >= kernel_start_pfn and new_pfn <= kernel_end_pfn) continue;

            pages[new_pfn] = .initFree();
            freeListAdd(Page{.pfn = @intCast(new_pfn)});
        }
    }
}

