const std = @import("std");
const kernel = @import("kernel");
const debug = kernel.debug;
const Thread = kernel.Thread;
const mem = kernel.mem;
const paging = kernel.mem.paging;
const VirtAddr = kernel.mem.VirtAddr;
const AddrSpace = kernel.mem.AddrSpace;
const Node = kernel.Node;
const Handle = kernel.Handle;
const Stream = kernel.Stream;
const Channel = kernel.Channel;
const FrameBuffer = kernel.video.FrameBuffer;
const helion = std.os.helion;
pub const Number = helion.syscall.Number;

pub fn do(num: Number, args: [6]usize) usize {
    return switch (num) {
        .print_debug => wrap(printDebug, args),

        .mmap => wrap(mmap, args),

        .spawn => wrap(spawn, args),
        .self_thread => wrap(selfThread, args),
        .yield => wrap(yield, args),

        .open => wrap(open, args),
        .read => wrap(read, args),
        .write => wrap(write, args),

        .frame_buffer_init => wrap(frameBufferInit, args),
        .frame_buffer_present => wrap(frameBufferPresent, args),


        .channel_init => wrap(channelInit, args),
        .channel_listen => wrap(channelListen, args),

        _ => @panic("todo: invalid syscall")
    };
}

const syscall_log_enabled = false;

// Trace system call paramters
fn logSyscall(comptime fmt: []const u8, args: anytype) void {
    if (syscall_log_enabled) std.log.debug(fmt, args);
}

fn printDebug(addr: VirtAddr, len: usize) !void  {
    _ = Stream.log.write(addr, len) catch {};
}

fn mmap(addr: usize, len: usize, flags: helion.MapFlags) !usize {
    const addr_space = Thread.current().addr_space;

    try mem.user.verifyInUserMemory(addr, len);

    const args = mem.AddrSpace.MmapArgs {
        .flags = flags,
        .addr = addr,
        .size = len,
        .backing = .anonymous,
    };

    return addr_space.mmap(args);
}

fn selfThread() !Thread.Id {
    return Thread.current().id;
}

fn yield() !void {
    logSyscall("yield()", .{});
    Thread.schedule.yield();
}

fn open(dir_hande: Handle.Id, path_addr: usize, path_len: usize, options: helion.OpenOptions) !Handle.Id {
    const current = Thread.current();

    var path_buf: [Node.path_max_size]u8 = undefined;
    const path = try Node.copyPathFromUser(&path_buf, path_addr, path_len);

    _ = dir_hande;
    const dir =  if (path[0] == '/') Node.root else @panic("todo: relative path");

    const node = try dir.open(path, options);
    const handle = try Handle.open(node, options);
    return current.handles.alloc(handle);
}

fn read(handle_id: Handle.Id, addr: VirtAddr, len: usize) !usize {
    logSyscall("read({}, {x}, {})", .{handle_id, addr, len});
    return readWrite(handle_id, addr, len, false);
}

fn write(handle_id: Handle.Id, addr: VirtAddr, len: usize) !usize {
    logSyscall("write({}, {x}, {})", .{handle_id, addr, len});
    return readWrite(handle_id, addr, len, true);
}

fn readWrite(handle_id: Handle.Id, addr: VirtAddr, len: usize, is_write: bool) !usize {
    const current = Thread.current();
    const handle = current.handles.get(handle_id) orelse return error.InvalidParam;

    return switch (handle) {
        .stream => |s| if (is_write) s.write(addr, len) else s.read(addr, len),
        else => error.InvalidParam,
    };
}

fn spawn(args_addr: VirtAddr) !Thread.Id {
    logSyscall("spawn(...)", .{});
    const current = Thread.current();
    const options = try mem.user.copySingleFrom(helion.SpawnOptions, args_addr);

    if (options.path_len >= options.path.len) return error.InvalidParam;
    const path = options.path[0..options.path_len];

    const open_exe_options = Node.OpenOptions{.type = .file};
    const exe_node = try Node.open(Node.root, path, open_exe_options);
    const file = if (exe_node.resource == .file) exe_node.resource.file else return error.NotFile;

    const new = try Thread.init(.{
        .kernel_worker = false,
        .start_ctx = .{.user = .{
            .file = file,
            .stdin  = current.handles.get(options.stdin)  orelse return error.InvalidParam,
            .stdout = current.handles.get(options.stdout) orelse return error.InvalidParam,
            .stderr = current.handles.get(options.stderr) orelse return error.InvalidParam,
        }}
    });

    return new.id;
}

fn channelInit(path_addr: VirtAddr, path_len: usize) !Handle.Id {
    const current = Thread.current();

    var path_buf: [Node.path_max_size]u8 = undefined;
    const path = try Node.copyPathFromUser(&path_buf, path_addr, path_len);

    const channel = try Channel.init(path);

    return try current.handles.alloc(.{.channel = channel});
}

fn channelListen(handle: Handle.Id) !Handle.Id {
    const current = Thread.current();

    const channel = try Channel.fromHandle(handle);
    const connection = try channel.listen();

    return current.handles.alloc(.{.stream = connection});
}

fn frameBufferInit(data_addr: VirtAddr) !void {
    const args = try mem.user.copySingleFrom(helion.FrameBufferOptions, data_addr);

    const current = Thread.current();
    const frame_buffer = try FrameBuffer.fromHandle(args.handle, current.handles); 

    const addr = try frame_buffer.map(current.addr_space);

    try mem.user.copySingleTo(helion.FrameBuffer, .{
        .height = frame_buffer.height,
        .width = frame_buffer.width,
        .stride = frame_buffer.stride,
        .format = frame_buffer.format,
        .data = @ptrFromInt(addr),
    }, data_addr);
}

fn frameBufferPresent(handle: Handle.Id) !void {
    const current = Thread.current();
    const frame_buffer = try FrameBuffer.fromHandle(handle, current.handles); 
    try frame_buffer.present();
}

pub inline fn wrap(comptime f: anytype, params: [6]usize) usize {
    const Args = std.meta.ArgsTuple(@TypeOf(f));
    var args: Args = undefined;

    const type_info = @typeInfo(Args).@"struct";
    inline for (type_info.field_types, 0..) |field, i| {
        args[i] = helion.syscall.fromWord(field, params[i]);
    }

    const res = @call(.auto, f, args);

    _ = res catch |err| {
        logSyscall("syscall error: {s}", .{@errorName(err)});
    };

    return helion.syscall.toWord(res); 
}
