pub const paging = @import("paging/root.zig");

pub const page_size = paging.page_size;
pub const huge_page_size = paging.huge_page_size;

pub const kernel_start_abs = 0xffffffffc0000000;

/// Start of the kernel Image
pub var kernel_paddr: usize = undefined;

/// Return pc-relative address of 'symbol'
pub fn symbolAddr(comptime symbol: []const u8) callconv(.@"inline") usize {
    const ptr =  @extern(*anyopaque, .{
        .name = symbol,
        .relocation = .pcrel,
        .visibility = .protected,
    });
    return @intFromPtr(ptr);
}

pub fn isKernelAddr(ptr: anytype) bool {
    return @intFromPtr(ptr) > (1 << 63);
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

/// Convert virtual to physical address
pub fn virtToPhys(ptr: anytype) usize {
    const addr = @intFromPtr(ptr);

    // Address in kernel Image
    if (addr >= symbolAddr("kernel_start") and addr < symbolAddr("kernel_end")) {
        return addr-symbolAddr("kernel_start");
    }

    @panic("todo");
}
