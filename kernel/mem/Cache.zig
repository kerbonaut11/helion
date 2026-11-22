const std = @import("std");
const kernel = @import("kernel");
const gpa = kernel.gpa;
const Atomic = kernel.sync.Atomic;
const Mutex = kernel.sync.Mutex;
const mem = kernel.mem;
const debug = kernel.mem.debug;
const Partition = kernel.BlockDevice.Partition;
const Frame = kernel.mem.Frame;
const Cache = @This();

const VTable = struct {
    /// Reads frame of data, frame.io_lock is aquired and must be released to when finished
    read_frame: *const fn (*Cache, *Frame) error{Io}!void,
};

lock: Mutex = .{},
frames: std.AutoArrayHashMapUnmanaged(usize, *Frame) = .empty,
vtable: *const VTable,

pub fn init(vtable: *const VTable) Cache {
    return .{
        .vtable = vtable,
    };
}

/// Get locked frame and byte offset into frame
pub fn get(cache: *Cache, offset: usize, write: bool) !struct{*Frame, usize} {
    const get_res = try cache.frames.getOrPut(gpa, offset);

    if (!get_res.found_existing) {
        get_res.value_ptr.* = try cache.initFrame(offset);
    }

    const frame = get_res.value_ptr.*;

    frame.io_lock.aquire();
    frame.flags.dirty |= write;

    return .{frame, 0};
}

fn initFrame(cache: *Cache, offset: usize) !*Frame {
    const frame = try Frame.initFile(cache, offset, 0);
    frame.io_lock.aquire();

    try cache.readFrame(frame);

    frame.lruBatch();

    return frame;
}

fn readFrame(cache: *Cache, frame: *Frame) !void {
    try cache.vtable.read_frame(cache, frame);
}

/// Requires lock
pub fn iterator(cache: *Cache, len: usize, offset: u64, write: bool) Iterator {
    return .{
        .cache = cache,
        .write = write,
        .idx = 0,
        .offset = offset,
        .bytes_left = len,
    };
}

pub const Iterator = struct {
    cache: *Cache,
    idx: usize,
    bytes_left: usize,
    write: bool,
    offset: u64,

    /// Get idx, frame data, and locked frame
    pub fn next(iter: *Iterator) !?struct{usize, []u8, *Frame} {
        if (iter.bytes_left == 0) return null;

        const frame, const frame_offset = try iter.cache.get(iter.offset / mem.page_size, iter.write);
        var data = frame.asBytes()[(frame_offset + iter.offset % mem.page_size)..];
        data.len = @min(iter.bytes_left, data.len);

        const old_idx = iter.idx;

        iter.bytes_left -= data.len;
        iter.idx += data.len;
        iter.offset += data.len;

        return .{old_idx, data, frame};
    }
};


