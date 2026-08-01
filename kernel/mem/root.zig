pub const paging = @import("paging/root.zig");

pub const page_size = paging.page_size;
pub const huge_page_size = paging.huge_page_size;

pub const kernel_start_abs = 0xffffffffc0000000;

/// Return pc-relative address of 'symbol'
pub fn symbolAddr(comptime symbol: []const u8) callconv(.@"inline") usize {
    const ptr =  @extern(*anyopaque, .{
        .name = symbol,
        .relocation = .pcrel,
        .visibility = .protected,
    });
    return @intFromPtr(ptr);
}

/// Clear uninitialized global variables to zero
pub fn clearBSS() void {
    const len = symbolAddr("bss_end")-symbolAddr("bss_start");
    @memset(@as([*]u8, @ptrFromInt(symbolAddr("bss_start")))[0..len], 0);
}

// Start of the kernel Image
//pub var kernel_paddr: usize = undefined;


