const std = @import("std");
const kernel = @import("kernel");
const gpa = kernel.gpa;
const Atomic = kernel.sync.Atomic;
const Mutex = kernel.sync.Mutex;
const debug = kernel.mem.debug;
const Partition = kernel.BlockDevice.Partition;
const Frame = kernel.mem.Frame;
const Cache = @This();

const VTable = struct {
    /// Reads frame of data, frame.io_lock is aquired and must be released to when finished
    read_frame: *const fn (*Cache, *Frame) void,
};

lock: Mutex = .{},
frames: std.AutoArrayHashMapUnmanaged(u32, *Frame) = .empty,
vtable: *const VTable,

pub fn init(vtable: *const VTable) Cache {
    return .{
        .vtable = vtable,
    };
}

/// Get locked frame and byte offset into frame
pub fn get(cache: *Cache, offset: u32, write: bool) !struct{*Frame, usize} {
    const get_res = try cache.frames.getOrPut(gpa, offset);

    if (!get_res.found_existing) {
        get_res.value_ptr.* = try cache.initFrame(offset);
    }

    const frame = get_res.value_ptr.*;

    frame.io_lock.aquire();
    frame.flags.dirty |= write;

    return .{frame, 0};
}

fn initFrame(cache: *Cache, offset: u32) !*Frame {
    const frame = try Frame.initFile(cache, offset, 0);
    frame.io_lock.aquire();

    try cache.readFrame(frame);

    frame.lruBatch();

    return frame;
}

fn readFrame(cache: *Cache, frame: *Frame) !void {
    cache.vtable.read_frame(cache, frame);
}
