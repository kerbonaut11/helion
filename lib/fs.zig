const std = @import("helion");
const Thread = std.Thread;
const ipc = std.ipc;
const syscall = std.syscall;

pub const Server = @import("fs/server.zig").Server;
pub const path = @import("fs/path.zig");
pub const Handle = @import("fs/Handle.zig");
pub const File = @import("fs/File.zig");
pub const Dir = @import("fs/Dir.zig");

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
    ReadOnlyFs,
};

pub const WriteError = error{BadFile};
pub const ReadError = error{BadFile};

pub const MapError = error{
    BadFile,
    InvalidParam,
} || std.mem.ShareMemError;

pub const GetSizeError = error{BadFile};

pub const Message = extern struct {
    pub const Opcode = enum(u32) {
        open,
        write,
        read,
        map,
        get_size,
    };

    pub const Open = extern struct {
        pub const opcode: Opcode = .open;
        path_ptr: [*]const u8,
        path_len: usize,
        options: OpenOptions,

        pub const Return = extern struct {
            driver: Thread.Id,
            file: Handle.Id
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

    pub const GetSize = extern struct {
        pub const opcode: Opcode = .get_size;
    };

    pub const Data = extern union {
        open: Open,
        write: Write,
        read: Read,
        map: Map,
        get_size: GetSize,
    };

    opcode: Opcode,
    file: Handle.Id,
    data: Data,
};
