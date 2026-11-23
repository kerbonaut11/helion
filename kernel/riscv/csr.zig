const kernel = @import("kernel");
const trap = kernel.trap;

pub inline fn read(comptime csr: @EnumLiteral()) CsrType(csr) {
    return asm volatile (
        "csrr %[result], " ++ @tagName(csr)
        : [result] "=r" (->CsrType(csr))
    );
}

pub inline fn write(comptime csr: @EnumLiteral(), val: CsrType(csr)) void {
    return asm volatile (
        "csrw " ++ @tagName(csr) ++ ", %[val]"
        :: [val] "r" (val)
    );
}


/// Set bits in csr
pub inline fn set(comptime csr: @EnumLiteral(), val: usize) void {
    return asm volatile (
        "csrs " ++ @tagName(csr) ++ ", %[val]"
        :: [val] "r" (val)
    );
}

/// Clear bits in csr
pub inline fn clear(comptime csr: @EnumLiteral(), val: usize) void {
    return asm volatile (
        "csrc " ++ @tagName(csr) ++ ", %[val]"
        :: [val] "r" (val)
    );
}

/// Type representing csr or raw usize
pub fn CsrType(comptime name: @EnumLiteral()) type {
    return switch (name) {
        .scause => Cause,
        .sstatus => Status,
        else => usize,
    };
}


pub const Cause = enum(usize) {
    pub const interrupt_bit = 1 << 63;

    software_interrupt       = interrupt_bit|1,
    timer_interrupt          = interrupt_bit|5,
    external_interrupt       = interrupt_bit|9,
    counter_overflow_interrupt = interrupt_bit|13,

    instruction_addres_misalinged = 0,
    instruction_acces_fault,
    illegal_instruction,
    breakpoint,
    load_addres_misaligned,
    load_acces_fault,
    store_addres_misaligned,
    store_acces_fault,
    /// Syscall
    ecall_from_u_mode,
    ecall_from_s_mode,
    ecall_from_m_mode = 11,
    instruction_page_fault,
    load_page_fault,
    store_page_fault = 15,
    double_trap,
    software_check = 18,
    hardware_error,
    _,

    pub fn toPageFaultCause(cause: Cause) trap.PageFaultCause {
        return switch (cause) {
            .load_page_fault => .read,
            .store_page_fault => .write,
            .instruction_page_fault => .execute,
            else => unreachable,
        };
    }

    pub fn isInterrupt(cause: Cause) bool {
        return @intFromEnum(cause) & interrupt_bit != 0;
    }
};

/// Value of sstatus
pub const Status = packed struct(usize) {
    _pad0: u1 = 0,
    supervisor_interrupt_enable: bool,
    _pad1: u3 = 0,
    supervisor_interrupt_enable_prev: bool,
    _pad5: u2 = 0,

    /// Trap originated from kernel
    trap_from_supervisor: bool,

    _pad2: u9 = 0,

    /// Allow kernel to access user memory
    access_user_memory: bool = true,

    _pad3: u13 = 0,

    /// User programs are alway run in 64bit mode
    user_bits: u2 = 2,

    _pad4: u30 = 0,
};
