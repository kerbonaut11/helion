const std = @import("std");
const kernel = @import("kernel");
const paging = kernel.mem.paging;
const Table = kernel.mem.paging.Table;
const PhysAddr = kernel.mem.PhysAddr;
const Entry = @This();

pub const not_present = std.mem.zeroes(Entry);

/// per architecture implementation
arch: paging.arch.Entry,

/// Returns leaf PTE pointing to 'paddr' with flags 'flags'
pub fn init(paddr: usize, flags: paging.Flags) Entry {
    return .{.arch = .init(paddr, flags)};
}

/// Returns branch PTE pointing to table
pub fn initBranch(table: Table) Entry {
    return .initBranchRaw(table.addr);
}

/// Returns branch PTE pointing to table at 'paddr' 
pub fn initBranchRaw(paddr: usize) Entry {
    return .{.arch = .initBranch(paddr)};
}

pub fn isPresent(entry: Entry) bool {
    return entry.arch.isPresent();
}

pub fn isLeaf(entry: Entry) bool {
    return entry.arch.isLeaf() and entry.arch.isPresent();
}

pub fn isBranch(entry: Entry) bool {
    return !entry.arch.isLeaf() and entry.arch.isPresent();
}

/// Returns address a leaf PTE points to
/// null if a branch or no present
pub fn getAddr(entry: Entry) ?PhysAddr {
    if (!entry.isLeaf()) return null;
    return entry.arch.getAddr();
}

/// Returns page table a branch PTE points to
/// null if a leaf or no present
pub fn getTable(entry: Entry) ?Table {
    if (!entry.isBranch()) return null;
    return .fromPhysAddr(entry.arch.getAddr());
}

/// Return permissions of entry
/// Empty flags if entry not present
pub fn getFlags(entry: Entry) paging.Flags {
    return entry.arch.getFlags();
}
