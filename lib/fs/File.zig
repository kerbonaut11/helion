const std = @import("helion");
const fs = std.fs;
const Handle = std.fs.Handle;
const File = @This();

handle: Handle,

pub fn read(file: *File, buf: []u8) !usize {
    return file.handle.read(buf);
}

pub fn write(file: *File, buf: []const u8) !usize {
    return file.handle.write(buf);
}

pub fn readAt(file: File, offset: u64, buf: []u8) !usize {
    return file.handle.readAt(offset, buf);
}

pub fn writeAt(file: File, offset: u64, buf: []const u8) !usize {
    return file.handle.writeAt(offset, buf);
}

pub fn mapFixed(file: File, addr: *anyopaque, len: usize, offset: usize, options: fs.MapOptions) !void {
    return file.handle.mapFixed(addr, len, offset, options);
}

pub fn map(file: File, len: usize, offset: usize, options: fs.MapOptions) !*align(std.mem.page_size) anyopaque {
    const addr = try std.mem.reserveRegion(len);
    try file.handle.mapFixed(addr, len, offset, options);
    return addr;
}

pub fn getSize(file: File) !u64 {
    return file.handle.getSize();
}
