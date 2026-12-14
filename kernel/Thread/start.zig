const std = @import("std");
const kernel = @import("kernel");
const Thread = kernel.Thread;
const File = kernel.fs.File;
const Elf = kernel.Elf;
const trap = kernel.trap;
const mem = kernel.mem;


pub const UserArgs = struct {
    file: *File,
};

pub fn userStart() callconv(.c) noreturn {
    const current = Thread.current();
    runUser(current.start_ctx.user) catch |err| {
        std.debug.panic("thread start: {}", .{err});
    };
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

