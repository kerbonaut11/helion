const std = @import("std");
const kernel = @import("kernel");
const gpa = kernel.gpa;
const Atomic = kernel.sync.Atomic;
const Page = kernel.mem.Page;
const Mutex = kernel.sync.Mutex;
const debug = kernel.mem.debug;
const Partition = kernel.BlockDevice.Partition;
const Cache = @This();

const VTable = struct {
    read_page: *const fn (*Cache, Page, u32) void,
};

lock: Mutex = .{},
pages: std.AutoArrayHashMapUnmanaged(u32, Page) = .empty,
vtable: *const VTable,

pub fn init(vtable: *const VTable) Cache {
    return .{
        .vtable = vtable,
    };
}


pub fn get(cache: *Cache, offset: u32, write: bool) !Page {
    const get_res = try cache.pages.getOrPut(gpa, offset);

    if (!get_res.found_existing) {
        get_res.value_ptr.* = try Page.allocFile(cache, offset);
    }

    const page= get_res.value_ptr.*;

    page.data().io_lock.aquire();
    page.data().flags.dirty |= write;

    if (!page.data().flags.present) try cache.readPage(page, offset);

    return page;
}

fn readPage(cache: *Cache, page: Page, offset: u32) !void {
    cache.vtable.read_page(cache, page, offset);
    page.data().flags.present = true;
}
