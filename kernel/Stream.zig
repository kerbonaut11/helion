const std = @import("std");
const kernel = @import("kernel");
const mem = kernel.mem;
const VirtAddr = kernel.mem.VirtAddr;
const debug = kernel.debug;
const Stream = @This();

const ReadError = error {Io, InvalidUserPtr};
const WriteError = error {Io, InvalidUserPtr};

const Vtable = struct {
    read: *const fn (*Stream, user_addr: VirtAddr, len: usize) ReadError!usize,
    write: *const fn (*Stream, user_addr: VirtAddr, len: usize) WriteError!usize,
};

vtable: *const Vtable,

pub fn upcast(comptime T: type, stream: *Stream) *T {
    return @fieldParentPtr("stream", stream);
}

pub fn read(stream: *Stream, addr: VirtAddr, len: usize) !usize {
    return stream.vtable.read(stream, addr, len);
}

pub fn write(stream: *Stream, addr: VirtAddr, len: usize) !usize {
    return stream.vtable.write(stream, addr, len);
}


pub fn failingRead(_: *Stream, _: VirtAddr, _: usize) !usize {
    return error.Io;
}


pub var log = Stream{.vtable = &.{
    .write = logWrite,
    .read = failingRead
}};

pub fn logWrite(_: *Stream, addr: VirtAddr, len: usize) !usize {
    var buf: [4096]u8 = undefined;
    var current_addr = addr;
    var len_left = len;

    while (len_left != 0) {
        const bytes_copied = @min(len_left, buf.len);
        try mem.user.copyFrom(u8, buf[0..bytes_copied], current_addr, bytes_copied);

        debug.log_writer.writeAll(buf[0..bytes_copied]) catch {};

        current_addr += bytes_copied;
        len_left -= bytes_copied;
    }

    debug.log_writer.flush() catch {};

    return len;
} 
