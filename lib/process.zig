const std = @import("helion");
const fs = std.fs;
const mem = std.mem;
const Dir = std.fs.Dir;
const Thread = std.Thread;
const Elf = std.Elf;

const SpawnError = error {
    FileNotFound,
    InvalidParam,
};

pub const SpawnOptions = struct {
    /// args[0] is path of executable
    args: []const []const u8,
};

pub const InitData = extern struct {
    const Arg = ?[*:0]const u8;

    args: [*:null] Arg,
};

const max_init_data_size = mem.mib / 2;

/// Create new child process
pub fn spawn(options: SpawnOptions) !Thread {
    if (options.args.len == 0) return SpawnError.InvalidParam;

    const file = try Dir.cwd.openFile(options.args[0], .{});
    const elf = try std.Elf.initFile(file);

    const root_thread = try spawnRootThread(options, elf.header.entry);
    
    for (elf.segments) |seg| {
        if (seg.type == .LOAD) try loadSegment(elf, seg, root_thread);
    }

    return root_thread;
}

fn spawnRootThread(_: SpawnOptions, entry: usize) !Thread {
    var args = std.Thread.NewArgs {
        .entry = entry,
        .new_address_space = true,
    };
    return Thread.initRaw(&args);
}

fn loadSegment(elf: Elf, segment: Elf.Segment, thread: Thread) !void {
    try mem.send(
        thread,
        segment.vaddr,
        @ptrCast(elf.data.ptr + segment.offset),
        std.mem.alignToNextPage(segment.filesz),
        .{
            .read = segment.flags.R,
            .write = segment.flags.W,
            .exec = segment.flags.X,
        },
    );
}

const InitDataAllocator = struct {
    buffer: []const u8,
    end_idx: usize,
    child_addr: usize,

    fn init(addr: usize) InitDataAllocator {
        const buf_addr = try std.mem.map(max_init_data_size, .{});
        return .{
            .buffer = @as([*]u8, @ptrCast(buf_addr))[0..max_init_data_size],
            .end_idx = 0,
            .child_addr = addr,
        };
    }

    // allocates and return slice and address in child addrspace
    fn alloc(allocator: *InitDataAllocator, comptime T: type, n: usize) !struct{[]T, usize} {
        allocator.end_idx = mem.alignUp(allocator.end_idx, @alignOf(T));

        const alloc_idx = allocator.end_idx;
        allocator.end_idx += @sizeOf(T) * n;

        if (allocator.end_idx > allocator.buffer.len) {
            @panic("todo: remap");
        }

        const slice: []T = @ptrCast(allocator.buffer[alloc_idx..allocator.end_idx]);

        return .{slice, allocator.child_addr + alloc_idx};
    }

    fn create(allocator: *InitDataAllocator, comptime T: type) !struct{*T, usize} {
        const slice, const child_addr = try allocator.alloc(T, 1);
        return .{&slice[0], child_addr};
    }
};

fn mapInitData(options: SpawnOptions, addr: usize) !void {
    var allocator = InitDataAllocator.init(addr);

    const data, _ = try allocator.create(InitData);
     
    const args, const args_addr = try allocator.alloc(InitData.Arg, options.args.len+1);
    args[options.args.len] = null;
    data.args = @ptrFromInt(args_addr);

    for (options.args, args) |arg_val, *arg_addr| {
        const arg_buf, const arg_addr_val = allocator.alloc(u8, arg_val.len + 1);
        @memcpy(arg_buf[0..arg_val.len], arg_val);
        arg_buf[arg_val.len] = 0;
        arg_addr.* = @ptrCast(arg_addr_val);
    }
}

