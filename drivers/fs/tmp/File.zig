const std = @import("helion");
const mem = std.mem;
const fs = std.fs;
const gpa = std.heap.gpa;
const Dir = @import("Dir.zig");
const File = @This();

parent: *Dir,
size: u64 = 0,
data: std.ArrayList(*[mem.page_size]u8) = .empty,

pub fn init(parent: *Dir) !*File {
    const file = try gpa.create(File);
    file.* = .{.parent = parent};
    return file;
}

// Get Slice into single data page
// Returns remaing size and new offset
fn getDataSlice(file: *File, offset: u64, size: usize) []u8 {
    const block = offset / mem.page_size;
    var slice = file.data.items[block][(offset % mem.page_size)..];
    slice.len = @min(slice.len, size, file.size-offset);
    return slice;
}

fn grow(file: *File, new_size: u64) void {
    const num_new_pages = (new_size / mem.page_size) + 1;

    for (0..(num_new_pages-file.data.items.len)) |_| {
        const page = page_allocator.alloc() catch return;
        @memset(page, 0);
        file.data.append(gpa, page) catch return;
    }

    file.size = new_size;
}

pub fn read(file: *File, offset: u64, buf: []u8) fs.ReadError!usize {
    var cur_offset = offset;
    var buf_left = buf;

    while (cur_offset != file.size and buf_left.len != 0) {
        const slice = file.getDataSlice(offset, buf_left.len);
        @memcpy(buf[0..slice.len], slice);
        cur_offset += slice.len;
        buf_left = buf_left[slice.len..];
    }

    return cur_offset - offset;
}

pub fn write(file: *File, offset: u64, buf: []const u8) fs.WriteError!usize {
    if (file.size < offset + buf.len) {
        file.grow(offset + buf.len);
    }

    var cur_offset = offset;
    var buf_left = buf;

    while (cur_offset != file.size and buf_left.len != 0) {
        const slice = file.getDataSlice(offset, buf_left.len);
        @memcpy(slice, buf[0..slice.len]);
        cur_offset += slice.len;
        buf_left = buf_left[slice.len..];
    }

    return cur_offset - offset;
}

pub fn map(file: *File, caller: std.Thread, addr: usize, len: usize, offset: u64, flags: fs.MapOptions) fs.MapError!void {
    if (offset+len > file.size) return fs.MapError.InvalidParam;

    const start_page = @divExact(offset, mem.page_size);
    const num_pages = std.math.divCeil(usize, len, mem.page_size) catch return fs.MapError.InvalidParam;

    for (0..num_pages) |i| {
        const page = file.data.items[start_page+i];
        try mem.sendMem(
            caller,
            addr+i*mem.page_size,
            @ptrCast(page),
            mem.page_size,
            flags.toMapFlags()
        );
    }
}

pub fn getSize(file: *File) u64 {
    return file.size;
}


const page_allocator = struct {
    var end_page: [*][mem.page_size]u8 = undefined;
    var free_list: std.ArrayList(*[mem.page_size]u8) = .empty;

    fn init() void {
        end_page = mem.reserveRegion(32 * mem.gib);
    }

    fn alloc() !*[mem.page_size]u8 {
        if (free_list.pop()) |page| return page;

        const page = &end_page[0];
        try std.mem.mapFixed(@ptrCast(page), page.len, .{});
        end_page += 1;
        return page;
    }
};
