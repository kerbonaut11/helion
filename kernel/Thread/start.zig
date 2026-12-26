const std = @import("std");
const kernel = @import("kernel");
const Thread = kernel.Thread;
const File = kernel.fs.File;
const Elf = kernel.Elf;
const Handle = kernel.Handle;
const trap = kernel.trap;
const irq = kernel.trap.irq;
const mem = kernel.mem;

pub const UserArgs = struct {
    file: *File,
    stdout: Handle,
    stdin: Handle,
    stderr: Handle,
};

pub fn start() callconv(.c) noreturn {
    const current = Thread.current();

    switch (current.start_ctx) {
        .user => |ctx| {
            runUser(ctx) catch |err| {
                std.debug.panic("thread start: {}", .{err});
            };
        },
        .irq_handler => |ctx| irq.handlerStart(ctx),
        .init => unreachable,
    }
}

/// Run current thread
pub fn runUser(args: UserArgs) !noreturn {
    const current = Thread.current();
    const elf = try Elf.init(args.file);

    var regs = trap.Regs.init();
    regs.setPc(elf.header.entry);
    
    {
        current.addr_space.lock.aquire();
        defer current.addr_space.lock.release();

        try elf.load(current.addr_space);

        regs.sp = try loadUserStack(current, elf);
    }

    try current.handles.set(.stdin, args.stdin);
    try current.handles.set(.stdout, args.stdout);
    try current.handles.set(.stderr, args.stderr);


    trap.@"return"(&regs);
}

/// Returns top of stack
fn loadUserStack(thread: *Thread, elf: Elf) !usize {
    const addr = elf.maxAddr();
    const size = mem.mib;

    _ = try thread.addr_space.mmap(.{
        .addr = addr,
        .size = size,
        .backing = .anonymous,
        .flags = .{
            .fixed = true,
        },
    });

    return addr+size;
}

