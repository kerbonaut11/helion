const std = @import("std");
const kernel = @import("kernel");
const mem = kernel.mem;
const gpa = kernel.gpa;
const VirtAddr = kernel.mem.VirtAddr;
const Atomic = kernel.sync.Atomic;
const Mutex = kernel.sync.Mutex;
const Stream = kernel.Stream;
const Handle = kernel.Handle;
const Thread = kernel.Thread;
const Node = kernel.Node;
const Channel = @This();

connect_lock: Mutex = .{},
listening: ?struct {
    thread: *Thread,
    connection: *Connection,
} = null,


pub fn init() !*Channel {
    const channel = try gpa.create(Channel);
    channel.* = .{};
    return channel;
}

pub fn fromHandle(id: Handle.Id) !*Channel {
    const handle = Thread.current().handles.get(id) orelse return error.InvalidParam;
    return switch (handle) {
        .channel => |c| c,
        else => error.InvalidParam,
    };
}

pub fn open(channel: *Channel, state: Node.OpenState) !Handle {
    if (state.was_created) {
        return .{.channel = channel};
    } else {
        return .{.stream = try channel.connect()};
    }
}

pub fn listen(channel: *Channel) !*Stream {
    const current = Thread.current();

    channel.connect_lock.aquire();

    const connection = try Connection.init();
    channel.listening = .{
        .thread = current,
        .connection = connection,
    };

    current.wait_state = .suspended;

    channel.connect_lock.release();

    while (true) {
        channel.connect_lock.aquire();
        if (channel.listening == null) break;
        channel.connect_lock.release();
        Thread.schedule.yield();
    }

    return &connection.stream;
}

pub fn connect(channel: *Channel) !*Stream {
    while (true) {
        channel.connect_lock.aquire();
        defer channel.connect_lock.release();

        const listening = channel.listening orelse {
            Thread.schedule.yield();
            continue;
        };
        channel.listening = null;

        listening.thread.setState(.ready);
        return &listening.connection.stream;
    }
}


const Connection = struct {
    stream: Stream,
    buffer: []u8,
    // indices need to be take mod buffer.len
    // write_idx >= read_idx
    read_idx: Atomic(usize),
    write_idx: Atomic(usize),

    pub fn init() !*Connection {
        const connection = try gpa.create(Connection);
        connection.* = .{
            .stream = .{.vtable = &.{
                .read = &read,
                .write = &write,
            }},
            .buffer = try gpa.alloc(u8, 4096),
            .read_idx = .init(0),
            .write_idx = .init(0),
        };
        return connection;
    }

    pub fn read(stream: *Stream, addr: VirtAddr, len: usize) !usize {
        const connection = stream.upcast(Connection);

        const idx, const read_size = connection.incReadIdx(len);

        const slice1, const slice2 = bufferSlice(connection, idx, read_size);

        try mem.user.copyTo(u8, slice1, addr, slice1.len);
        try mem.user.copyTo(u8, slice2, addr+slice1.len, slice2.len);

        return read_size;
    }

    /// Increments read_idx by atmost len and returns buffer_idx and read size
    fn incReadIdx(connection: *Connection, len: usize) struct{usize, usize} {
        while (true) {
            const read_idx = connection.read_idx.load(.monotonic);
            const write_idx = connection.write_idx.load(.monotonic);
            const bytes_in_buffer = write_idx - read_idx;
            const read_size = @min(bytes_in_buffer, len);

            if (connection.read_idx.cmpxchgStrong(read_idx, read_idx+read_size, .monotonic, .monotonic) != null) continue;

            return .{read_idx % connection.buffer.len, read_size};
        }
    }

    pub fn write(stream: *Stream, addr: VirtAddr, len: usize) !usize {
        const connection = stream.upcast(Connection);

        const idx, const write_size = connection.incWriteIdx(len);

        const slice1, const slice2 = bufferSlice(connection, idx, write_size);

        try mem.user.copyFrom(u8, slice1, addr, slice1.len);
        try mem.user.copyFrom(u8, slice2, addr+slice1.len, slice2.len);

        return write_size;
    }

    fn incWriteIdx(connection: *Connection, len: usize) struct{usize, usize} {
        while (true) {
            const read_idx = connection.read_idx.load(.monotonic);
            const write_idx = connection.write_idx.load(.monotonic);
            const buffer_capacity_left = connection.buffer.len - (write_idx - read_idx);
            const write_size = @min(buffer_capacity_left, len);

            if (connection.write_idx.cmpxchgStrong(write_idx, write_idx+write_size, .monotonic, .monotonic) != null) continue;

            return .{write_idx % connection.buffer.len, write_size};
        }
    }

    /// [|slice2|     |slice1|]
    ///            idx^
    /// slice1.len + slice2.len = len
    fn bufferSlice(connection: *Connection, idx: usize, len: usize) struct{[]u8, []u8} {
        var slice1 = connection.buffer[idx..];
        slice1.len = @min(slice1.len, len);

        const slice2 = connection.buffer[0..len-slice1.len];

        return .{slice1, slice2};
    }
};
