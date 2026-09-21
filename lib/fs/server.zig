const std = @import("helion");
const fs = std.fs;
const Thread = std.Thread;
const ipc = std.ipc;
const mem = std.mem;
const syscall = std.syscall;

/// Handles passing file system calls to driver
///
/// Required methods:
/// pub fn open(*Dir, path: []const u8, options: fs.OpenOptions) !Server.OpenResult
///
/// pub fn read(*File, offset: u64, []u8) !usize 
/// pub fn write(*File, offset: u64, []const u8) !usize
/// pub fn map(*File, caller: std.Thread, addr: usize, len: usize, offset: u64, fs.MapOptions) !void
/// pub fn getSize(*File) !u64

pub fn Server(comptime File: type, comptime Dir: type) type { return struct {
    const map_max_size = 4 * mem.gib;

    /// Caller buffers are mapped to this address
    map_addr: *anyopaque,

    // Tagged pointers of File or Dir
    items: std.HandleList(*anyopaque, fs.Handle.Id) = .empty,

    allocator: std.mem.Allocator,

    self_thread: Thread,

    const Tag = enum(u1) {
        file,
        dir
    };

    pub const OpenResult = union(enum) {
        local_file: *File,
        local_dir: *Dir,
    };

    pub fn init(allocator: std.mem.Allocator) !@This() {
        return .{
            .map_addr = try mem.reserveRegion(map_max_size),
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
            .open => wrapCall(caller, server.open(caller, msg.file, msg.data.open)),
            .read => wrapCall(caller, server.read(caller, msg.file, msg.data.read)),
            .write => wrapCall(caller, server.write(caller, msg.file, msg.data.write)),
            .map => wrapCall(caller, server.map(caller, msg.file, msg.data.map)),
            .get_size => wrapCall(caller, server.getSize(msg.file)),
        }
    }

    fn wrapCall(caller: Thread, res: anytype) void {
        ipc.reply(caller, syscall.toWord(res)) catch {};
    }

    fn read(server: *@This(), caller: Thread, file_id: fs.Handle.Id, msg: fs.Message.Read) fs.ReadError!usize {
        const buf = try server.mapCallerSlice(caller, @intFromPtr(msg.buf_ptr), msg.buf_len);
        const file = try server.getFile(file_id);
        return file.read(msg.offset, buf);
    }

    fn write(server: *@This(), caller: Thread, file_id: fs.Handle.Id, msg: fs.Message.Write) fs.WriteError!usize {
        const buf = try server.mapCallerSlice(caller, @intFromPtr(msg.buf_ptr), msg.buf_len);
        const file = try server.getFile(file_id);
        return file.write(msg.offset, buf);
    }

    fn open(server: *@This(), caller: Thread, file_id: fs.Handle.Id, msg: fs.Message.Open) fs.OpenError!fs.Message.Open.Return {
        const path = try server.mapCallerSlice(caller, @intFromPtr(msg.path_ptr), msg.path_len);
        const dir = try server.getDir(file_id);
        const new: OpenResult = try dir.open(path, msg.options);

        return switch (new) {
            .local_file => |new_file| .{
                .driver = server.self_thread.id,
                .file = try server.addFile(new_file),
            },

            .local_dir => |new_dir| .{
                .driver = server.self_thread.id,
                .file = try server.addDir(new_dir),
            }
        };
    }

    fn map(server: *@This(), caller: Thread, file_id: fs.Handle.Id, msg: fs.Message.Map) fs.MapError!void {
        const file = try server.getFile(file_id);

        if (!mem.isAligned(msg.addr, mem.page_size)) return error.InvalidParam;
        if (!mem.isAligned(msg.offset, mem.page_size)) return error.InvalidParam;
        
        try file.map(caller, msg.addr, msg.len, msg.offset, msg.options);
    }

    fn getSize(server: *@This(), file_id: fs.Handle.Id) fs.GetSizeError!u64 {
        const file = try server.getFile(file_id);
        return file.getSize();
    }

    fn addItem(server: *@This(), ptr: *anyopaque, tag: Tag) !fs.Handle.Id {
        const raw = @intFromPtr(ptr) | @intFromEnum(tag);
        return server.items.alloc(@ptrFromInt(raw), server.allocator);
    }

    fn getItem(server: *@This(), id: fs.Handle.Id) !struct{*anyopaque, Tag} {
        const raw = @intFromPtr(server.items.get(id) orelse return error.BadFile);
        return .{
            @ptrFromInt(raw & ~@as(usize, 1)),
            @enumFromInt(raw & 1),
        };
    }

    fn getFile(server: *@This(), id: fs.Handle.Id) !*File {
        const ptr, const tag = try server.getItem(id);
        if (tag != .file) return error.BadFile;
        return @ptrCast(@alignCast(ptr));
    }
    fn getDir(server: *@This(), id: fs.Handle.Id) !*Dir {
        const ptr, const tag = try server.getItem(id);
        if (tag != .dir) return error.BadFile;
        return @ptrCast(@alignCast(ptr));
    }

    pub fn addFile(server: *@This(), file: *File) !fs.Handle.Id {
        return server.addItem(@ptrCast(file), .file);
    }
    pub fn addDir(server: *@This(), dir: *Dir) !fs.Handle.Id {
        return server.addItem(@ptrCast(dir), .dir);
    }


    fn mapCallerSlice(server: *@This(), caller: Thread, addr: usize, len: usize) ![]u8 {
        // TODO: size check
        const page_addr = std.mem.alignDown(addr, mem.page_size);
        const end_page= std.mem.alignUp(addr+len, mem.page_size);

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

