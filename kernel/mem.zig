const std = @import("std");
const kernel = @import("kernel");
const debug = kernel.debug;

pub const Cache  = @import("mem/Cache.zig");
pub const paging = @import("mem/paging.zig");
pub const PageFlags = paging.Flags;
pub const kernelMapTo = paging.kernelMapTo;
pub const kernelMap = paging.kernelMap;

pub const page_size = paging.page_size;
pub const huge_page_size = paging.huge_page_size;

/// Size of root level page
const vmem_zone_size = 0x8000000000; 
/// Diffrent zones of virtual memory
pub const kernel_start_abs = 0xffffffffc0000000;
pub const phys_mirror_start = 0xffff800000000000;
pub const mmio_start = 0xffff800000000000 + vmem_zone_size*1;
pub const heap_start = 0xffff800000000000 + vmem_zone_size*2;
pub const page_array = 0xffff800000000000 + vmem_zone_size*3;

pub const Frame = @import("mem/Frame.zig");
pub const page = @import("mem/page.zig");
pub const heap = @import("mem/heap.zig");
pub const gpa = heap.gpa;

pub const AddrSpace = @import("mem/AddrSpace.zig");

pub const user = @import("mem/user.zig");

pub const kib = 1024;
pub const mib = 1024*kib;
pub const gib = 1024*mib;

/// Start of the kernel Image
pub var kernel_paddr: PhysAddr = undefined;

/// Return pc-relative address of 'symbol'
pub fn symbolAddr(comptime symbol: []const u8) callconv(.@"inline") usize {
    const ptr =  @extern(*anyopaque, .{
        .name = symbol,
        .relocation = .pcrel,
        .visibility = .protected,
    });
    return @intFromPtr(ptr);
}

/// Size of kernel text, bss and data in physical memory
pub fn kernelSize() usize {
    return symbolAddr("kernel_end") - symbolAddr("kernel_start");
}

pub fn isKernelAddr(ptr: anytype) bool {
    return addrToInt(ptr) > (1 << 63);
}

/// Clear uninitialized global variables to zero
fn clearBSS() void {
    const len = symbolAddr("bss_end")-symbolAddr("bss_start");
    @memset(@as([*]u8, @ptrFromInt(symbolAddr("bss_start")))[0..len], 0);
}


/// Setup virtual memory required for the kernel
pub fn initKernelMemory() void {
    clearBSS();
    kernel_paddr = symbolAddr("kernel_start");
    paging.mapToHHM();
    paging.initPhysMirror();
}

pub const VirtAddr = usize;
pub const PhysAddr = usize;

/// Convert virtual to physical address
pub fn virtToPhys(ptr: anytype) ?PhysAddr {
    const addr = @intFromPtr(ptr);

    // Address in kernel Image
    if (addr >= symbolAddr("kernel_start") and addr < symbolAddr("kernel_end")) {
        return addr-symbolAddr("kernel_start");
    }

    const paddr, _ = paging.virtToPhys(paging.Table.getRoot(), addr) orelse return null;

    return paddr;
}

/// Convert physical to virtual address
pub fn physToVirt(addr: PhysAddr) VirtAddr {
    return physToPtr(VirtAddr, addr);
}

/// Conver physical address to pointer of type 'T'
pub fn physToPtr(comptime T: type, addr: PhysAddr) T {
    return @ptrFromInt(addr+phys_mirror_start);
}

pub fn divCeil(a: usize, b: usize) usize {
    return std.math.divCeil(usize, a, b) catch unreachable;
}
pub fn alignUp(addr: usize, @"align": usize) usize {
    return std.mem.alignForward(usize, addr, @"align");
}

pub fn alignDown(addr: usize, @"align": usize) usize {
    return std.mem.alignBackward(usize, addr, @"align");
}

pub fn alignToPage(addr: usize) usize {
    return std.mem.alignBackward(usize, addr, page_size);
}

pub fn alignToNextPage(addr: usize) usize {
    return std.mem.alignForward(usize, addr, page_size);
}

// Conver pointer to usize or return usize
pub fn addrToInt(x: anytype) usize {
    return if (@typeInfo(@TypeOf(x)) == .pointer) @intFromPtr(x) else x;
} 

pub fn isAligned(addr: anytype, @"align": usize) bool {
    return addrToInt(addr) % @"align" == 0;
}

pub fn isPageAligned(addr: anytype) bool {
    return isAligned(addr, page_size);
}


pub const kernel_stacks_start = 0xffff830000000000;
// address where the next kernel stack will be allocated
var kernel_stack_addr: VirtAddr = 0xffff830000000000;
pub const kernel_stack_size = mib;

/// Allocate a stack for the kernel to handle syscall.
/// Returns top of allocated stack
pub fn allocKernelStack() !VirtAddr {
    try kernelMap(kernel_stack_addr, kernel_stack_size, .{});
    kernel_stack_addr += kernel_stack_size;
    return kernel_stack_addr;
}

pub fn allocPage() !PhysAddr {
    const desc = page.allocator.alloc(0) catch return allocPageInit();
    return desc.physAddr();
}

fn allocPageInit() !PhysAddr {
    if (!alloc_early_pages) return error.OutOfMemory;
    defer num_early_pages += 1;
    return kernel_paddr + kernelSize() + num_early_pages * page_size;
}

pub var alloc_early_pages = true;
pub var num_early_pages: usize = 0;

pub var regions: std.ArrayList(Region) = .empty;

/// Range of physical memory
pub const Region = struct {
    const Type = enum {
        free,
        reserved,
    };

    start: PhysAddr,
    end: PhysAddr,
    type: Type,

    fn cmp(a: Region, b: Region) std.math.Order {
        if (a.start > b.end) return .gt;
        if (a.end < b.start) return .lt;
        return .eq;
    }
    
    fn size(region: Region) usize {
        return region.end - region.start;
    }

    fn contains(region: Region, addr: PhysAddr) bool {
        return addr >= region.start and addr < region.end;
    }

    fn insertPointCmp(new_start: usize, other: Region) bool {
        return new_start > other.start;
    }

    /// Add new region; must no overlap with other region
    pub fn add(start: PhysAddr, end: PhysAddr, ty: Type) !void {
        const insert_idx = std.sort.partitionPoint(Region, regions.items, start, insertPointCmp);

        if (insert_idx < regions.items.len) debug.assert(end <= regions.items[insert_idx].start);
        if (insert_idx != 0 and insert_idx-1 < regions.items.len) debug.assert(start >= regions.items[insert_idx-1].end);

        try regions.insert(gpa, insert_idx, .{
            .start = start,
            .end = end,
            .type = ty,
        });
    }

    /// Log info about regions
    pub fn printInfo() void {
        var total_usable: usize = 0;

        for (regions.items) |region| {
            if (region.type == .free) total_usable += region.size();
            std.log.info("region: {x:016}-{x:016} {s}", .{region.start, region.end, @tagName(region.type)});
        }

        std.log.info("total usable memory: {Bi}", .{total_usable});
    }
};


