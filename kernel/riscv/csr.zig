pub inline fn read(comptime csr: @EnumLiteral()) usize {
    return asm volatile (
        "csrr %[result], " ++ @tagName(csr)
        : [result] "=r" (->usize)
    );
}

pub inline fn write(comptime csr: @EnumLiteral(), val: usize) void {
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

const _read = read;
const _write = write;


pub const Cause = enum(usize) {
    pub const interrupt_bit = 1 << 63;

    s_software_interrupt       = interrupt_bit|1,
    m_software_interrupt       = interrupt_bit|3,
    s_timer_interrupt          = interrupt_bit|5,
    m_timer_interrupt          = interrupt_bit|7,
    s_external_interrupt       = interrupt_bit|9,
    m_external_interrupt       = interrupt_bit|11,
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

    pub fn read() Cause {
        return @enumFromInt(_read(.scause));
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

    pub fn read() Status {
        return @bitCast(_read(.sstatus));
    }
};
