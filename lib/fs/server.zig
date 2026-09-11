const std = @import("std");
const helion = @import("helion");
const fs = helion.fs;
const Thread = helion.Thread;
const ipc = helion.ipc;
const mem = helion.mem;

pub fn Operations(comptime File: type)  type { return struct {
    write: fn (file: *File, buf: []const u8) fs.WriteError!usize,
};}

pub fn Server(comptime File: type, comptime operations: Operations(File)) type { return struct {
    pub const ops = operations;

    /// Caller buffers map to this address
    map_addr: *anyopaque,
    map_max_size: usize,

    files: helion.HandleList(File, fs.FileId),

    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator, map_addr: *anyopaque, map_max_size: usize) @This() {
        return .{
            .map_addr = map_addr,
            .map_max_size = map_max_size,
            .files = .empty,
            .allocator = allocator,
        };
    }

    pub fn run(server: *@This()) noreturn {
        while (true) {
            const thread, const msg = ipc.receive(fs.Message);
            server.handleCall(thread, msg);
        }
    }

    fn handleCall(server: *@This(), caller: Thread, msg: fs.Message) void {
        (switch (msg.opcode) {
            .write => ipc.reply(caller, server.write(caller, msg.data.write)),
        }) catch {};
    }

    fn write(server: *@This(), caller: Thread, msg: fs.Message.Write) !usize {
        const buf = try server.mapCallerSlice(caller, @intFromPtr(msg.buf_ptr), msg.buf_len);
        const file = try server.getFile(msg.file);
        return ops.write(file, buf);
    }

    fn getFile(server: *@This(), id: fs.FileId) !*File {
        return server.files.get(id) orelse return error.BadFd;
    }

    pub fn addFile(server: *@This(), file: *File) fs.FileId {
        return server.files.alloc(file, server.allocator);
    }

    fn mapCallerSlice(server: *@This(), caller: Thread, addr: usize, len: usize) ![]const u8 {
        // TODO: size check
        const page_addr = std.mem.alignBackward(usize, addr, mem.page_size);
        const end_page= std.mem.alignForward(usize, addr+len, mem.page_size);

        mem.takeMem(
            caller,
            server.map_addr,
            page_addr,
            end_page-page_addr,
            .{.write = true}
        ) catch @panic("TODO: map error");

        return @as([*]u8, @ptrCast(server.map_addr))[addr%mem.page_size..][0..len];
    }
};}

