const std = @import("helion");
const syscall = std.syscall;
const Thread = @This();

pub const Id = enum(u32) {
    nil = std.math.maxInt(u32),
    _,

    pub fn format(id: Id, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        try writer.print("t{X}", .{@intFromEnum(id)});
    }
};

id: Id,

pub const nil = Thread{.id = .nil};

pub fn format(t: Thread, writer: *std.Io.Writer) std.Io.Writer.Error!void {
    try writer.print("{f}", .{t.id});
}

pub const NewArgs = extern struct {
    /// IN address of _start function
    entry: usize, 

    /// IN Create new address space
    new_address_space: bool,

    /// OUT Id of new thread
    thread_id: Thread.Id = undefined,
};

pub fn initRaw(args: *NewArgs) !Thread {
    try syscall.do(syscall.Error!void, .new_thread, .{args});
    return .{.id = args.thread_id};
}

const SpawnOptions = struct {
    stack_size: usize = std.mem.mib * 2,
};

pub fn spawn(comptime entry: anytype, args: std.meta.ArgsTuple(@TypeOf(entry)), options: SpawnOptions) !Thread {
    const wrapped_entry = struct {
        fn f(args_ptr: *const anyopaque) void {
            const args_tuple = @as(*const std.meta.ArgsTuple(@TypeOf(entry)), @ptrCast(@alignCast(args_ptr))).*;

            thread_spawn_lock.release();

            @call(.auto, entry, args_tuple);
        }
    }.f;

    const new = try spawnRaw(&wrapped_entry, @ptrCast(&args), options);

    // make sure args doesnt go out of scope
    while (thread_spawn_lock.locked.load(.monotonic)) {
        yieldTo(new) catch {};
    }

    return new;
}

fn spawnRaw(entry: *const fn(*const anyopaque) void, args: *const anyopaque, options: SpawnOptions) !Thread {
    thread_spawn_lock.aquire();

    const stack = try std.mem.map(options.stack_size, .{});

    new_thread_storage = .{
        .stack_top = @intFromPtr(stack) + options.stack_size,
        .entry = @ptrCast(entry),
        .args = args,
    };

    var spawn_args = NewArgs{
        .entry = @intFromPtr(&threadEntry),
        .new_address_space = false,
    };

    return Thread.initRaw(&spawn_args);
}

fn threadEntry() callconv(.naked) noreturn {
    switch (std.arch) {
        .riscv => asm volatile (
            "call threadStart"
            :: [sp] "{sp}" (new_thread_storage.stack_top),
        ),
    }
}

export fn threadStart() void {
    const entry: *const fn (*const anyopaque) void = @alignCast(@ptrCast(new_thread_storage.entry));
    entry(new_thread_storage.args);
    while (true) {}
}

var thread_spawn_lock = std.Mutex{};
/// Used to pass stack,entry and args to new threads
export var new_thread_storage: extern struct {
    // keep first field
    stack_top: usize,
    // *const fn (*anyopaque) not allowed in extern struct
    entry: *const anyopaque,
    args: *const anyopaque,
} = undefined;


pub fn yield() void {
    _ = yieldTo(.nil);
}

const YieldToError = error{ThreadNotFound};

pub fn yieldTo(thread: Thread) !void {
    return syscall.do(YieldToError!void, .yield, .{thread});
}

/// Thread handle of caller
pub fn self() Thread {
    return .{.id = syscall.do(Thread.Id, .self_thread, .{})};
}
