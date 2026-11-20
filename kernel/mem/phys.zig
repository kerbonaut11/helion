//! State of one physical page

const std = @import("std");
const kernel = @import("kernel");
const Mutex = kernel.sync.Mutex;
const Atomic = kernel.sync.Atomic;
const Cpu = kernel.Cpu;
const mem = kernel.mem;
const Region = kernel.mem.Region;
const PhysAddr = kernel.mem.PhysAddr;
const Cache = kernel.mem.Cache;

/// Sparsely mapped array, indexed by pfn
pub var pages: [*]Data = @ptrFromInt(mem.page_array);

var lock: Mutex = .{};
var free_head: Page.Optional = .nil;

pub const Data = struct {
    const Kind = enum(u8) {
        free,
        /// Kernel anonymous memory
        kernel, 
        /// User anonymous memory
        anonymous,
        /// User file backed memory
        file,
    };

    const LruNode = struct {
        next: Page.Optional,
        prev: Page.Optional,

        fn init(page: Page) LruNode {
            const cpu = Cpu.current();

            const head = cpu.page_head;
            cpu.page_head = .init(page);

            if (head.unwrap()) |next| {
                next.data().extra.lru.prev = .init(page);
            }

            return .{
                .prev = .nil,
                .next = head,
            };
        }
    };

    kind: Kind,
    io_lock: Mutex = .{},
    flags: packed struct {
        dirty: bool = false,
        present: bool = false,
    },

    /// Page offset in mapping
    offset: u32,
    /// Object containing page
    mapping: union {
        none: void,
        cache: *Cache,
    },
    extra: union {
        kernel: void,
        free: struct {next: Page.Optional},
        lru: LruNode,
    },

    pub fn initFree(next: Page.Optional) Data {
        return .{
            .kind = .free,
            .offset = undefined,
            .flags = .{},
            .mapping = .{.none = {}},
            .extra = .{.free = .{.next = next}}
        };
    }

    pub fn initKernel() Data {
        return .{
            .kind = .kernel,
            .offset = undefined,
            .flags = .{},
            .mapping = .{.none = {}},
            .extra = .{.kernel = {}}
        };
    }

    pub fn initFile(page: Page, cache: *Cache, offset: u32) Data {
        return .{
            .kind = .file,
            .offset = offset,
            .flags = .{},
            .mapping = .{.cache = cache},
            .extra = .{.lru = .init(page)}
        };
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


    pub fn data(page: Page) *Data {
        return &pages[page.pfn];
    }

    pub fn fromPhys(addr: mem.PhysAddr) Page {
        return .{.pfn = @divExact(addr, mem.page_size)};
    }

    pub fn physAddr(page: Page) PhysAddr {
        return page.pfn * mem.page_size;
    }

    fn freeListAdd(page: Page) void {
        page.data().* = .initFree(free_head);
        free_head = .init(page);
    }

    fn freeListPop() ?Page {
        const page = (free_head.unwrap()) orelse return null;
        free_head = page.data().extra.free.next;
        return page;
    }

    pub fn allocKernel() !Page {
        lock.aquire();
        defer lock.release();

        const page = freeListPop() orelse return error.OutOfMemory;
        page.data().* = .initKernel();
        return page;
    } 

    pub fn allocFile(cache: *Cache, offset: u32) !Page {
        lock.aquire();
        defer lock.release();

        const page = freeListPop() orelse return error.OutOfMemory;
        page.data().* = .initFile(page, cache, offset);
        return page;
    } 

    fn free(page: Page) void {
        lock.aquire();
        defer lock.release();

        page.data().* = .initFree();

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

                pages[new_pfn] = .initFree(.nil);
                freeListAdd(Page{.pfn = @intCast(new_pfn)});
            }
        }
    }
};
