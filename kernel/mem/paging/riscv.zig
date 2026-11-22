const std = @import("std");
const kernel = @import("kernel");
const mem = kernel.mem;
const paging = kernel.mem.paging;
const csr = kernel.riscv.csr;

pub const table_size = 512;
pub const page_size = 4096;
pub const huge_page_size = table_size*page_size;

pub const Entry = packed struct(u64) {
    pub const not_present = std.mem.zeroes(Entry);

    valid: bool = true,
    read: bool,
    write: bool,
    execute: bool,
    user: bool,
    global: bool,
    //TODO: change this if svade 
    accessed: bool = false,
    dirty: bool = false,
    _pad0: u2 = 0,
    addr: u44,
    _pad1: u9 = 0,
    n: bool = false,

    pub fn init(paddr: usize, flags: paging.Flags) Entry {
        return .{
            .valid = true,
            .read = flags.read,
            .write = flags.write,
            .execute = flags.execute,
            .user = flags.user,
            .global = flags.global,
            .addr = @truncate(@divExact(paddr, page_size)),
        };
    }

    pub fn initBranch(paddr: usize) Entry {
        return .{
            .valid = true,
            .read = false,
            .write = false,
            .execute = false,
            .user = false,
            .global = false,
            .addr = @truncate(@divExact(paddr, page_size)),
        };
    }

    pub fn isPresent(e: Entry) bool {
        return e.valid;
    }

    pub fn isLeaf(e: Entry) bool {
        return e.read or e.write or e.execute;
    }

    pub fn getAddr(e: Entry) usize {
        return @as(usize, e.addr) << 12;
    }

    pub fn getFlags(entry: Entry) paging.Flags {
        return .{
            .read = entry.read,
            .write = entry.write,
            .execute = entry.execute,
            .global = entry.global,
            .user = entry.user,
            .no_cache = false,
        };
    }
};

pub fn getRoot() usize {
    return csr.read(.satp) << 12;
}

pub fn setRoot(table: usize) void {
    csr.write(.satp, (9 << 60) | @divExact(table, page_size));
    asm volatile ("sfence.vma");
}

pub fn fence() void {
    asm volatile ("sfence.vma");
}
