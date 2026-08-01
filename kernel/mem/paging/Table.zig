const kernel = @import("kernel");
const paging = kernel.mem.paging;
const Table = @This();

pub const entry_count = 512;
pub const Entry = @import("Entry.zig");
pub const Entries = [entry_count]Entry;

entries: *Entries,
paddr: usize,

pub fn makeRoot(table: Table) void {
    paging.arch.setRoot(table.paddr);
}
