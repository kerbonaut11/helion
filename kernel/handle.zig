//! Userspace opened resource refrenced by file descriptor
const std = @import("std");
const kernel = @import("kernel");
const gpa = kernel.gpa;
const RefCount = kernel.RefCount;
const Mutex = kernel.sync.Mutex;
const File = kernel.fs.File;
const Dir = kernel.fs.Dir;
const Stream = kernel.Stream;
const Channel = kernel.Channel;
const FrameBuffer = kernel.video.FrameBuffer;
const Node = kernel.Node;

pub const Handle = union(enum) {
    free,
    nil,
    node: *Node,
    file: File.Handle,
    dir: Dir.Handle,
    frame_buffer: *FrameBuffer,
    stream: *Stream,
    channel: *Channel,

    fn checkNotFree(handle: Handle) ?Handle {
        return if (handle == .free) null else handle;
    }

    pub const Id = std.os.helion.Handle;

    /// Creates user handle from node
    pub fn open(node: *Node, state: Node.OpenState) !Handle {
        _ = try checkType(node, state.options);

        return switch (node.resource) {
            .none => .{.node = node},
            .file => |file| .{.file = try file.open(state.options)},
            .dir => |dir| .{.dir = try dir.open(state.options)},
            .frame_buffer => |fb| .{.frame_buffer = try fb.open(state)},
            .stream => |s| .{.stream = s},
            .channel => |c| try c.open(state),
        };
    }

    fn checkType(node: *Node, options: Node.OpenOptions) !void {
        switch (options.type) {
            .any => {},
            .file => if (node.resource != .file) return error.NotFile,
            .dir => if (node.resource != .dir) return error.NotDir,
            .frame_buffer => if (node.resource != .frame_buffer) return error.InvalidParam,
            .channel => if (node.resource != .channel) return error.InvalidParam,
        }
    }

    pub const List = struct {
        ref_count: RefCount = .{},
        lock: Mutex = .{},
        array: std.ArrayList(Handle) = .empty,

        pub fn init() !*List {
            const list = try gpa.create(List);
            list.* = .{};
            return list;
        }

        var kernel_dummy = List{};

        pub fn getKernel() *List {
            return kernel_dummy.addRef();
        }

        pub const addRef = RefCount.addRefFn(List);
        pub const releaseRef = RefCount.releaseRefFn(List);

        fn getPtr(list: *List, handle: Handle.Id) ?*Handle {
            const raw_handle: i32 = @backingInt(handle);
            if (raw_handle < 0 or raw_handle >= list.array.items.len) return null;
            return &list.array.items[@intCast(raw_handle)];
        }

        pub fn get(list: *List, handle: Handle.Id) ?Handle {
            list.lock.aquire();
            defer list.lock.release();

            const ptr = list.getPtr(handle) orelse return null;
            return checkNotFree(ptr.*);
        }

        /// Returns old value or null if handle is out of bounds
        pub fn set(list: *List, handle: Handle.Id, val: Handle) !void {
            list.lock.aquire();
            defer list.lock.release();

            if (@backingInt(handle) < 0) return error.InvalidParam;
            while (@backingInt(handle) >= list.array.items.len) {
                try list.array.append(gpa, .free);
            }

            const ptr = list.getPtr(handle) orelse unreachable;
            ptr.* = val;
        }

        pub fn alloc(list: *List, val: Handle) !Handle.Id {
            list.lock.aquire();
            defer list.lock.release();

            try list.array.append(gpa, val);
            return @enumFromInt(list.array.items.len-1);
        }
    };
};
