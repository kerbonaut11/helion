const std = @import("std");
const helion = @import("helion");
const Thread = helion.Thread;
const ipc = helion.ipc;
const syscall = helion.syscall;

pub const Server = @import("fs/server.zig").Server;

pub const OpenOptions = packed struct(usize) {
    write: bool = false,
    /// Create file if it doesnt exit
    create: bool = false,
    /// Enforces type of opened file / gives type of create file
    type: enum(u2) {file, dir, any} = .any,

    _pad: u60 = 0,
};

pub const Message = extern struct {
    pub const Opcode = enum(u32) {
        open,
        write,
        read,
    };

    pub const Open = extern struct {
        pub const opcode: Opcode = .open;
        path_ptr: [*]const u8,
        path_len: usize,
        options: OpenOptions,

        pub const Return = extern struct {
            driver: Thread.Id,
            file: File.Id
        };
    };

    pub const Write = extern struct {
        pub const opcode: Opcode = .write;
        buf_ptr: [*]const u8,
        buf_len: usize,
    };

    pub const Read = extern struct {
        pub const opcode: Opcode = .read;
        buf_ptr: [*]u8,
        buf_len: usize,
    };

    pub const Data = extern union {
        open: Open,
        write: Write,
        read: Read,
    };

    opcode: Opcode,
    file: File.Id,
    data: Data,
};

pub const File = struct {
    pub const Id = enum(u32) {
        nil = std.math.maxInt(u32),
        _,
    };

    driver_thread: Thread,
    id: Id,

    fn call(file: File, comptime T: type, data: anytype) T {
        const opcode = @TypeOf(data).opcode;
        const message = Message {
            .opcode = opcode,
            .file = file.id,
            .data = @unionInit(Message.Data, @tagName(opcode), data)
        };
        const res = ipc.call(usize, file.driver_thread, message) catch return error.BadFile;
        return syscall.fromWord(T, res);
    }

    pub fn open(file: File, path: []const u8, options: OpenOptions) OpenError!File {
        const msg = Message.Open{.path_ptr = path.ptr, .path_len = path.len, .options = options};
        const res = try file.call(OpenError!Message.Open.Return, msg);

        return .{
            .driver_thread = .{.id = res.driver},
            .id = res.file,
        };
    }

    pub fn read(file: File, buf: []u8) ReadError!usize {
        return file.call(ReadError!usize, Message.Read{.buf_ptr = buf.ptr, .buf_len = buf.len});
    }

    pub fn write(file: File, buf: []const u8) WriteError!usize {
        return file.call(WriteError!usize, Message.Write{.buf_ptr = buf.ptr, .buf_len = buf.len});
    }
};

pub const OpenError = error{BadFile};
pub const WriteError = error{BadFile};
pub const ReadError = error{BadFile};
