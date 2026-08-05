const std = @import("std");
const kernel = @import("kernel");
const mem = kernel.mem;
const paging = kernel.mem.paging;
const debug = kernel.debug;
const Mutex = kernel.sync.Mutex;
const PhysAddr = mem.PhysAddr;
const VirtAddr = mem.VirtAddr;

const page_size = kernel.mem.paging.page_size;
const huge_page_size = kernel.mem.paging.huge_page_size;
const Table = kernel.mem.paging.Table;
const Flags = kernel.mem.paging.Flags;

fn pageSize(is_huge: bool) usize {
    return if (is_huge) huge_page_size else page_size;
}

fn mapPage(virt_addr: VirtAddr, phys_addr: PhysAddr, flags: Flags, is_huge: bool) !void {
    debug.assertAligned(virt_addr, pageSize(is_huge));
    debug.assertAligned(phys_addr, pageSize(is_huge));

    var table = Table.getRoot();

    for (0..paging.num_layers-1-@as(u32, @intFromBool(is_huge))) |level| {
        const idx = paging.virtAddrPart(virt_addr, @intCast(level));

        std.log.debug("level {}: {}", .{level, idx});

        table = table.entries[idx].getTable() orelse blk: {
            const new = try Table.alloc();
            table.entries[idx] = Table.Entry.initBranch(new);
            break :blk new;
        };
    }

    const idx = paging.virtAddrPart(virt_addr, @intFromBool(is_huge));
    table.entries[idx] = Table.Entry.init(phys_addr, flags);
}

pub fn rawMapTo(virt_addr: VirtAddr, phys_addr: PhysAddr, len: usize, flags: Flags) !void {
    debug.assertAligned(virt_addr, page_size);
    debug.assertAligned(phys_addr, page_size);
    debug.assertAligned(len, page_size);

    if (len == 0) return;

    const is_huge = 
        len >= mem.huge_page_size
        and mem.isAligned(virt_addr, huge_page_size)
        and mem.isAligned(phys_addr, huge_page_size);

    try mapPage(virt_addr, phys_addr, flags, is_huge);

    return rawMapTo(virt_addr+pageSize(is_huge), phys_addr+pageSize(is_huge), len-pageSize(is_huge), flags);
}

pub fn rawMap(virt_addr: VirtAddr, len: usize, flags: Flags) !void {
    debug.assertAligned(virt_addr, page_size);
    debug.assertAligned(len, page_size);

    if (len == 0) return;

    const is_huge = 
        len >= mem.huge_page_size
        and mem.isAligned(virt_addr, huge_page_size)
        and false;

    const page = if (is_huge) @panic("todo") else try mem.allocPage();

    try mapPage(virt_addr, page, flags, is_huge);

    return rawMap(virt_addr+pageSize(is_huge), len-pageSize(is_huge), flags);
}

var kernel_lock: Mutex = .{};

/// Maps kernel virtual address to fixed physical address
pub fn kernelMapTo(virt_addr: VirtAddr, phys_addr: PhysAddr, len: usize, flags: Flags) !void {
    debug.assert(mem.isKernelAddr(virt_addr));
    debug.assert(!flags.user);

    kernel_lock.aquire();
    defer kernel_lock.release();

    try rawMapTo(virt_addr, phys_addr, len, flags);
}

/// Maps kernel virtual address to allocated pages 
pub fn kernelMap(virt_addr: VirtAddr, len: usize, flags: Flags) !void {
    debug.assert(mem.isKernelAddr(virt_addr));
    debug.assert(!flags.user);

    kernel_lock.aquire();
    defer kernel_lock.release();

    try rawMap(virt_addr, len, flags);
}

