const kernel = @import("kernel");

pub const irq = @import("trap/irq.zig");
pub const riscv = @import("trap/riscv.zig");

const arch = switch (kernel.arch) {
    .riscv => riscv,
};

pub const init = arch.init;
pub const @"return" = arch.ret;

pub const interruptEnabled = arch.interruptEnabled;
pub const waitForInterrupt = arch.waitForInterrupt;

pub fn interruptEnable(on: bool) bool {
    const prev = interruptEnabled();
    arch.interruptEnable(on);
    return prev;
}
