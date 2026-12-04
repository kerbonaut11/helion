const kernel = @import("kernel");
const Mutex = kernel.sync.Mutex;
const mem = kernel.mem;
const Cache = kernel.mem.Cache;
const Frame = kernel.mem.Frame;
const Node = kernel.Node;
const File = @This();

size: u64,
cache: Cache,
node: *Node,

pub fn lock(file: *File) *Mutex {
    return &file.cache.lock;
}

pub fn readKernel(file: *File, offset: u64, buf: []u8) !void {
    return file.transferKernel(offset, buf, false);
}

pub fn writeKernel(file: *File, offset: u64, buf: []const u8) !void {
    return file.transferKernel(offset, @constCast(buf), true);
}

fn transferKernel(file: *File, offset: u64, buf: []u8, write: bool) !void {
    file.lock().aquire();
    defer file.lock().release();

    if (offset+buf.len > file.size) return error.InvalidParam;

    var iter = file.cache.iterator(buf.len, offset, write);

    while (try iter.next()) |entry| {
        const idx, const data, const frame = entry;

        if (write) {
            @memcpy(data, buf[idx..][0..data.len]);
        } else {
            @memcpy(buf[idx..][0..data.len], data);
        }

        frame.io_lock.release();
    }
}

pub fn fromCache(cache: *Cache) *File {
    return @fieldParentPtr("cache", cache);
}

pub fn upcast(file: *File, comptime T: type) *T {
    return @fieldParentPtr("interface", file);
}

pub fn open(file: *File, options: Node.OpenOptions) !Handle {
    _ = options;
    return .{.file = file};
}

pub const Handle = struct {
    file: *File,

};
