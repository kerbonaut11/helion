const std = @import("std");
const helion = @import("helion");

pub const Server = @import("fs/server.zig").Server;

pub const Message = extern struct {
    pub const Opcode = enum(u32) {
        write,
    };


    pub const Write = extern struct {
        file: FileId,
        buf_ptr: [*]const u8,
        buf_len: usize,
    };

    opcode: Opcode,
    data: extern union {
        write: Write
    },
};

pub const FileId = enum(u32){_};

pub const WriteError = error{};
