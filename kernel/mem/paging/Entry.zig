const kernel = @import("kernel");
const paging = kernel.mem.paging;
const Entry = @This();

/// per architecture implementation
arch: paging.arch.Entry,

/// Returns leaf PTE pointing to 'paddr' with flags 'flags'
pub fn init(paddr: usize, flags: paging.Flags) Entry {
    return .{.arch = .init(paddr, flags)};
}

/// Returns branch PTE pointing to table at 'paddr' 
pub fn initBranchRaw(paddr: usize) Entry {
    return .{.arch = .initBranch(paddr)};
}
