const std = @import("std");
const kernel = @import("kernel");
const Mutex = kernel.sync.Mutex;
const mem = kernel.mem;

/// Sparsely mapped array, indexed by pfn
pub var descs: [*]Desc = @ptrFromInt(mem.page_array);

/// Log 2 size and align of frame
pub const Order = u4;

/// Tagged pointer to e.g Frame
pub const Desc = extern struct {
    const Tag = enum (u3) {
        free,
        kernel,
    };

    raw: u64,

    fn init(ptr: ?*align(8) anyopaque, tag: Tag) Desc {
        return .{.raw = @intFromPtr(ptr) | @backingInt(tag)};
    }

    fn getTag(desc: Desc) void {
        return @fromBackingInt(@truncate(desc.raw));
    }

    fn getPtr(desc: Desc) ?*align(8) anyopaque {
        return @ptrFromInt(desc.raw & ~@as(usize, 0b111));
    }

    fn nextFree(desc: *Desc) ?*Desc {
        return @ptrCast(desc.getPtr());
    }

    fn initFree(next: ?*Desc) Desc {
        return .init(@ptrCast(next), .free);
    }

    pub fn initKernel() Desc {
       return .init(null, .kernel);
    }

    pub inline fn pfn(desc: *Desc) usize {
        return @as([*]Desc, @ptrCast(desc)) - descs;
    }

    pub inline fn physAddr(desc: *Desc) usize {
        return desc.pfn() * mem.page_size;
    }
};

pub const allocator = struct {
    var lock: Mutex = .{};
    var free_head: ?*Desc = null;

    pub inline fn alloc(order: Order) !*Desc {
        std.debug.assert(order == 0); // TODO
        lock.aquire();
        defer lock.release();

        return freeListPop() orelse return error.OutOfMemory;
    } 

    fn freeListAdd(desc: *Desc) void {
        desc.* = .initFree(free_head);
        free_head = desc;
    }

    fn freeListPop() ?*Desc {
        const desc = free_head orelse return null;
        free_head = desc.nextFree();
        return desc;
    }

    pub fn init() !void {
        var last_mapped_array_page: usize = 0;

        for (mem.regions.items) |free_region| {
            if (free_region.type != .free) continue;

            var array_page = mem.alignToPage(@intFromPtr(&descs[free_region.start / mem.page_size]));
            const end_array_page = mem.alignToPage(@intFromPtr(&descs[free_region.end / mem.page_size]));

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

                freeListAdd(&descs[new_pfn]);
            }
        }
    }
};
