const std = @import("helion");
const fs = std.fs;
const ipc = std.ipc;
const syscall = std.syscall;
const Thread = std.Thread;
const Message = fs.Message;
const Handle = @This();

pub const Id = enum(u32) {
    nil = std.math.maxInt(u32),
    _,
};

offset: u64 = 0,
driver_thread: Thread,
id: Id,

fn call(file: Handle, comptime T: type, data: anytype) T {
    const opcode = @TypeOf(data).opcode;
    const message = fs.Message {
        .opcode = opcode,
        .file = file.id,
        .data = @unionInit(Message.Data, @tagName(opcode), data)
    };
    const res = ipc.call(usize, file.driver_thread, message) catch return error.BadFile;
    return syscall.fromWord(T, res);
}

pub fn open(file: Handle, rel_path: []const u8, options: fs.OpenOptions) fs.OpenError!Handle {
    const msg = Message.Open{.path_ptr = rel_path.ptr, .path_len = rel_path.len, .options = options};
    const res = try file.call(fs.OpenError!Message.Open.Return, msg);

    return .{
        .driver_thread = .{.id = res.driver},
        .id = res.file,
        .offset = 0,
    };
}

pub fn read(file: *Handle, buf: []u8) !usize {
    const bytes_read = try file.readAt(file.offset, buf);
    file.offset += bytes_read;
    return bytes_read;
}

pub fn write(file: *Handle, buf: []const u8) !usize {
    const bytes_written = try file.writeAt(file.offset, buf);
    file.offset += bytes_written;
    return bytes_written;
}

pub fn readAt(file: Handle, offset: u64, buf: []u8) !usize {
    const msg = Message.Read{.offset = offset, .buf_ptr = buf.ptr, .buf_len = buf.len};
    return file.call(fs.ReadError!usize, msg);
}

pub fn writeAt(file: Handle, offset: u64, buf: []const u8) !usize {
    const msg = Message.Write{.offset = offset, .buf_ptr = buf.ptr, .buf_len = buf.len};
    return file.call(fs.WriteError!usize, msg);
}

pub fn mapFixed(file: Handle, addr: *anyopaque, len: usize, offset: usize, options: fs.MapOptions) !void {
    const msg = Message.Map{
        .addr = @intFromPtr(addr),
        .len = len,
        .offset = offset,
        .options = options,
    };
    return file.call(fs.MapError!void, msg);
}

pub fn getSize(file: Handle) !u64 {
    return file.call(fs.GetSizeError!u64, Message.GetSize{});
}

