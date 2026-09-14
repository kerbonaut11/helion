const std = @import("std");
const helion = @import("helion");
const fs = helion.fs;
const Thread = helion.Thread;
const ipc = helion.ipc;
const mem = helion.mem;
const syscall = helion.syscall;

pub fn Server(comptime File: type) type { return struct {
    /// Caller buffers map to this address
    map_addr: *anyopaque,
    map_max_size: usize,

    files: helion.HandleList(File, fs.File.Id),

    allocator: std.mem.Allocator,

    self_thread: Thread,

    pub const OpenResult = union(enum) {
        local_file: *File,
    };

    pub fn init(allocator: std.mem.Allocator, map_addr: *anyopaque, map_max_size: usize) @This() {
        return .{
            .map_addr = map_addr,
            .map_max_size = map_max_size,
            .files = .empty,
            .allocator = allocator,
            .self_thread = .self(),
        };
    }

    pub fn run(server: *@This()) noreturn {
        while (true) {
            const thread, const msg = ipc.receive(fs.Message);
            server.handleCall(thread, msg);
        }
    }

    fn handleCall(server: *@This(), caller: Thread, msg: fs.Message) void {
        switch (msg.opcode) {
            .open => {
                const res = server.open(caller, msg.file, msg.data.open);
                ipc.reply(caller, syscall.toWord(res)) catch {};
            },

            .read => {
                const res = server.read(caller, msg.file, msg.data.read);
                ipc.reply(caller, syscall.toWord(res)) catch {};
            },

            .write => {
                const res = server.write(caller, msg.file, msg.data.write);
                ipc.reply(caller, syscall.toWord(res)) catch {};
            },
        }
    }

    fn read(server: *@This(), caller: Thread, file_id: fs.File.Id, msg: fs.Message.Read) !usize {
        const buf = try server.mapCallerSlice(caller, @intFromPtr(msg.buf_ptr), msg.buf_len);
        const file = try server.getFile(file_id);
        return file.read(buf);
    }

    fn write(server: *@This(), caller: Thread, file_id: fs.File.Id, msg: fs.Message.Write) !usize {
        const buf = try server.mapCallerSlice(caller, @intFromPtr(msg.buf_ptr), msg.buf_len);
        const file = try server.getFile(file_id);
        return file.write(buf);
    }

    fn open(server: *@This(), caller: Thread, file_id: fs.File.Id, msg: fs.Message.Open) !fs.Message.Open.Return {
        const path = try server.mapCallerSlice(caller, @intFromPtr(msg.path_ptr), msg.path_len);
        const file = try server.getFile(file_id);
        const new: OpenResult = try file.open(path, msg.options);

        return switch (new) {
            .local_file => .{
                .driver = server.self_thread.id,
                .file = try server.addFile(file),
            }
        };
    }

    fn getFile(server: *@This(), id: fs.File.Id) !*File {
        return server.files.get(id) orelse return error.BadFile;
    }

    pub fn addFile(server: *@This(), file: *File) !fs.File.Id {
        return server.files.alloc(file, server.allocator);
    }

    fn mapCallerSlice(server: *@This(), caller: Thread, addr: usize, len: usize) ![]u8 {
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

