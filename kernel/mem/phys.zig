//! State of one physical page

const std = @import("std");
const kernel = @import("kernel");
const Mutex = kernel.sync.Mutex;
const Atomic = kernel.sync.Atomic;
const mem = kernel.mem;
const Region = kernel.mem.Region;
const PhysAddr = kernel.mem.PhysAddr;

/// Sparsely mapped array, indexed by pfn
pub var pages: [*]Data = @ptrFromInt(mem.page_array);

var lock: Mutex = .{};
var free_head: Page.Optional = .nil;

pub const Data = extern union {
    allocated: extern struct{ref_count: Atomic(u16)},
    free: extern struct{next: Page.Optional},

    pub fn initFree() Data {
        return .{.free = .{.next = .nil}};
    }

    pub fn initAllocated() Data {
        return .{.allocated = .{.ref_count = .init(1)}};
    }
};

pub const Page = extern struct {
    pub const Optional = extern struct {
        pub const nil = Optional{.page = .{.pfn = std.math.maxInt(u32)}};

        page: Page,

        pub fn init(page: Page) Optional {
            return .{.page = page};
        }

        pub fn isNil(page: Optional) bool {
            return page.page.pfn == nil.page.pfn;
        }

        pub fn unwrap(page: Optional) ?Page {
            if (page.isNil()) return null;
            return page.page;
        }

        pub fn eq(a: Optional, b: anytype) bool {
            return a.page.pfn == @as(u32, @bitCast(b));
        }
    };

    pfn: u32,


    pub fn getData(page: Page) *Data {
        return &pages[page.pfn];
    }

    pub fn addRef(page: Page) Page {
        _ = page.getData().allocated.ref_count.fetchAdd(1, .monotonic);
        return page;
    }

    pub fn releaseRef(page: Page) void {
        if (page.getData().allocated.ref_count.fetchSub(1, .monotonic) == 1) {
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
        page.getData().* = .{.free = .{.next = free_head}};
        free_head = .init(page);
    }

    fn freeListPop() ?Page {
        const page = (free_head.unwrap()) orelse return null;
        free_head = page.getData().free.next;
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
};
