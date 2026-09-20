const std = @import("helion");
const Thread = std.Thread;
const ipc = std.ipc;
const syscall = std.syscall;

pub const Server = @import("fs/server.zig").Server;
pub const path = @import("fs/path.zig");

pub const OpenOptions = packed struct(usize) {
    write: bool = false,
    /// Create file if it doesnt exit
    create: bool = false,
    /// Enforces type of opened file / gives type of create file
    type: enum(u2) {file, dir, any} = .any,

    _pad: u60 = 0,
};

pub const MapOptions = packed struct(usize) {
    read: bool = true,
    write: bool = false,
    exec: bool = false,
    _pad: u61 = 0,

    pub fn toMapFlags(options: MapOptions) std.mem.MapFlags {
        return .{
            .exec = options.exec,
            .write = options.write,
            .read = options.read,
        };
    }
};


pub const OpenError = error{
    BadFile,
    IsNotDir,
    IsDir,
    FileNotFound,
    OutOfMemory,
};

pub const WriteError = error{BadFile};
pub const ReadError = error{BadFile};

pub const MapError = error{
    BadFile,
    InvalidParam,
} || std.mem.ShareMemError;

pub const Message = extern struct {
    pub const Opcode = enum(u32) {
        open,
        write,
        read,
        map,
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
        offset: u64,
        buf_ptr: [*]const u8,
        buf_len: usize,
    };

    pub const Read = extern struct {
        pub const opcode: Opcode = .read;
        offset: u64,
        buf_ptr: [*]u8,
        buf_len: usize,
    };

    pub const Map = extern struct {
        pub const opcode: Opcode = .map;

        offset: u64,
        addr: usize,
        len: usize,
        options: MapOptions,
    };

    pub const Data = extern union {
        open: Open,
        write: Write,
        read: Read,
        map: Map,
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

    offset: u64,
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

    pub fn open(file: File, rel_path: []const u8, options: OpenOptions) OpenError!File {
        const msg = Message.Open{.path_ptr = rel_path.ptr, .path_len = rel_path.len, .options = options};
        const res = try file.call(OpenError!Message.Open.Return, msg);

        return .{
            .driver_thread = .{.id = res.driver},
            .id = res.file,
            .offset = 0,
        };
    }

    pub fn read(file: *File, buf: []u8) ReadError!usize {
        const bytes_read = try file.readAt(file.offset, buf);
        file.offset += bytes_read;
        return bytes_read;
    }

    pub fn write(file: *File, buf: []const u8) WriteError!usize {
        const bytes_written = try file.writeAt(file.offset, buf);
        file.offset += bytes_written;
        return bytes_written;
    }

    pub fn readAt(file: File, offset: u64, buf: []u8) ReadError!usize {
        const msg = Message.Read{.offset = offset, .buf_ptr = buf.ptr, .buf_len = buf.len};
        return file.call(ReadError!usize, msg);
    }

    pub fn writeAt(file: File, offset: u64, buf: []const u8) WriteError!usize {
        const msg = Message.Write{.offset = offset, .buf_ptr = buf.ptr, .buf_len = buf.len};
        return file.call(WriteError!usize, msg);
    }

    pub fn map(file: File, addr: *anyopaque, len: usize, offset: usize, options: MapOptions) MapError!void {
        const msg = Message.Map{
            .addr = @intFromPtr(addr),
            .len = len,
            .offset = offset,
            .options = options,
        };
        return file.call(MapError!void, msg);
    }
};
