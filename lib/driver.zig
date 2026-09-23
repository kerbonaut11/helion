const std = @import("helion");
const mem = std.mem;
const syscall = std.syscall;

const root = @import("root");

pub const virtio = @import("driver/virtio.zig");

pub fn entry() callconv(.naked) void {
    asm volatile (
        \\ li a0, %[sys_map] 
        \\ lla a1, bss_start 
        \\ lla a2, bss_size 
        \\ li a3, %[bss_flags]
        \\ ecall

        \\.clear_bss_loop:
        \\ sd zero, 0(a1)
        \\ addi a1, a1, 8
        \\ addi a2, a2, -8
        \\ bnez a2, .clear_bss_loop

        \\ li a0, %[sys_map] 
        \\ lla a1, bss_start
        \\ lla t0, bss_size + 0x1000
        \\ add a1, a1, t0
        \\ lla a2, %[stack_size] 
        \\ li a3, %[bss_flags]
        \\ ecall

        \\ add sp, a1, a2
        \\ jal _driverPreMain
        :: [stack_size] "i" (0x10000),
           [bss_flags] "i" (mem.MapFlags{.write = true}),
           [sys_map] "i" (syscall.Number.map)
    );
}

fn driverPreMain() callconv(.c) void {
    root.main() catch |err| {
        std.debug.panic("driver {s} fatal error: {}", .{root.driver_name, err});
    };

    while (true) {}
}

comptime {
    if (@hasDecl(root, "driver_name")) {
        @export(&entry, .{.name = "_start"});
        @export(&driverPreMain, .{.name = "_driverPreMain"});
    }
}
