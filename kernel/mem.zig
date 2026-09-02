const std = @import("std");
const usrlib = @import("usrlib");

pub const paging = @import("mem/paging.zig");
pub const PageFlags = paging.Flags;
pub const kernelMapTo = paging.kernelMapTo;
pub const kernelMap = paging.kernelMap;

pub const page_size = paging.page_size;
pub const huge_page_size = paging.huge_page_size;

pub const kernel_start_abs = 0xffffffffc0000000;
pub const phys_mirror_start = 0xffff800000000000;
pub const mmio_start = 0xffff810000000000;

pub const phys = @import("mem/phys.zig");

pub const allocPage = phys.allocPage;
pub const freePage = phys.freePage;
pub const Region = phys.Region;
pub const addRegion = phys.addRegion;

pub const heap = @import("mem/heap.zig");
pub const gpa = heap.allocator;

pub const AddrSpace = @import("mem/AddrSpace.zig");

pub const user = @import("mem/user.zig");
pub const UserSlice = user.Slice;
pub const UserSliceConst = user.SliceConst;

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

pub fn imageSize() usize {
    return physToPtr(*usrlib.initrd.Header, initrdPhysAddr()).image_size;
}

pub fn initrdPhysAddr() usize {
    return kernel_paddr + alignUp(symbolAddr("kernel_end") - symbolAddr("kernel_start"), page_size);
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

pub fn alignUp(addr: usize, @"align": usize) usize {
    return std.mem.alignForward(usize, addr, @"align");
}

pub fn alignDown(addr: usize, @"align": usize) usize {
    return std.mem.alignBackward(usize, addr, @"align");
}

// Conver pointer to usize or return usize
pub fn addrToInt(x: anytype) usize {
    return if (@typeInfo(@TypeOf(x)) == .pointer) @intFromPtr(x) else x;
} 

pub fn isAligned(addr: anytype, @"align": usize) bool {
    return std.mem.isAligned(addrToInt(addr), @"align");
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
