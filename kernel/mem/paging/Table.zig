const kernel = @import("kernel");
const mem = kernel.mem;
const debug = kernel.debug;
const paging = kernel.mem.paging;
const PhysAddr = kernel.mem.PhysAddr;
const Table = @This();

pub const entry_count = 512;
pub const Entry = @import("Entry.zig");
pub const Entries = [entry_count]Entry;

entries: *Entries,
addr: PhysAddr,

pub fn getRoot() Table {
    return .fromPhysAddr(paging.arch.getRoot());
}

pub fn makeRoot(table: Table) void {
    paging.arch.setRoot(table.addr);
}

pub fn alloc() !Table {
    const table = Table.fromPhysAddr(try mem.allocPage());
    @memset(table.entries, .not_present);
    return table;
}

/// Get table in page at 'addr'
pub fn fromPhysAddr(addr: PhysAddr) Table {
    debug.assertAligned(addr, mem.page_size);
    return .{
        .addr = addr,
        .entries = mem.physToPtr(*Entries, addr),
    };
}


