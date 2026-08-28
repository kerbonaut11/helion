const usrlib = @import("usrlib");

pub const InitHeader = extern struct {
    /// Start of mapping in virtual memory
    pub const base_addr: usize = 0x10000; 

    pub const magic_val: u32 = @bitCast(@as([4]u8, "init".*));

    magic: u32 = magic_val,

    text_size: *const anyopaque,
    ro_data_size: *const anyopaque,
    data_size: *const anyopaque,
    bss_size: *const anyopaque,

    entry: *const anyopaque,
};

extern const text_size: u8;
extern const ro_data_size: u8;
extern const data_size: u8;
extern const bss_size: u8;

export const header linksection(".header") = InitHeader {
    .text_size = @ptrCast(&text_size),
    .ro_data_size = @ptrCast(&ro_data_size),
    .data_size = @ptrCast(&data_size),
    .bss_size = @ptrCast(&bss_size),

    .entry = @ptrCast(&_start)
};

export var stack: [0x20000]u8 align(16) = undefined;
export var stack2: [0x20000]u8 align(16) = undefined;

export fn _start() callconv(.naked) noreturn {
    asm volatile (
        \\ lla sp, stack+%[stack_size]
        \\ jal main
        :: [stack_size] "i" (stack.len)
    );
}

export fn main() noreturn {
    _ = usrlib.printDebug("Hello, World!\n");

    var args = usrlib.NewThreadArgs{.new_address_space = false, .entry = @intFromPtr(&testRecv)};
    _ = usrlib.newThread(&args);

    _ = usrlib.syscall(usize, .send, .{args.thread_id});
    _ = usrlib.printDebug("send\n");
    _ = usrlib.yieldTo(args.thread_id);

    while (true) {}
}

fn testRecv() callconv(.naked) void {
    asm volatile (
        \\ lla sp, stack2+%[stack_size]
        \\ jal testRecvInner
        :: [stack_size] "i" (stack2.len)
    );
}

export fn testRecvInner() noreturn {
    _ = usrlib.syscall(usize, .receive, .{});
    _ = usrlib.printDebug("received\n");
    _ = usrlib.yieldTo(@enumFromInt(0));
   while (true) {}
}
