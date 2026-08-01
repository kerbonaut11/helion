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

