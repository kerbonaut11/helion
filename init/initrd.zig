const std = @import("helion");
const mem = std.mem;
const Header = std.initrd.Header;
const FileInfo = std.initrd.FileInfo;

export var initrd_paddr: usize linksection(".data") = undefined;

const header: *const Header = @ptrFromInt(map_addr);
pub var files: []const FileInfo = undefined;

// fixed mapping start with header
const map_addr = 0x1_0000_0000;
const map_size = 16*1024*1024;

pub fn init() !void {
    try mem.mapFixedTo(@ptrCast(header), initrd_paddr, map_size, .{.write = false});
    if (!std.mem.eql(u8, &header.magic, &Header.magic_val)) return error.InvalidInitrd;

    files.ptr = getMultiPtr(FileInfo, @sizeOf(Header));
    files.len = header.num_files;

    for (files) |file| {
        std.log.debug("file: {s}", .{file.name()});
    }
}

/// returns pointer to data in initrd
pub fn getPtr(comptime T: type, offset: usize) *const T {
    return @ptrFromInt(map_addr + offset);
}

pub fn getMultiPtr(comptime T: type, offset: usize) [*]const T {
    return @ptrCast(getPtr(T, offset));
}

/// returns pointer to data of file in initrd
pub fn getFPtr(comptime T: type, file: FileInfo, offset: usize) *const T {
    return @ptrFromInt(map_addr + file.data_offset + offset);
}

pub fn getFMultiPtr(comptime T: type, file: FileInfo, offset: usize) [*]const T {
    return @ptrCast(getFPtr(T, file, offset));
}

pub fn getFileData(file: FileInfo) []align(mem.page_size) const u8 {
    return @alignCast(getFMultiPtr(u8, file, 0)[0..file.data_size]);
}

pub fn findFile(name: []const u8) ?FileInfo {
    for (files) |file| {
        if (std.mem.eql(u8, file.name(), name)) {
            return file;
        }
    }

    return null;
}
