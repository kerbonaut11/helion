const helion = @import("helion");
const mem = helion.mem;
const syscall = helion.syscall;

pub fn entry() callconv(.@"inline") void {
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
        \\ jal main
        :: [stack_size] "i" (0x10000),
           [bss_flags] "i" (mem.MapFlags{.write = true}),
           [sys_map] "i" (syscall.Number.map)
    );
}
