const std = @import("std");
const kernel = @import("kernel");
const mem = kernel.mem;
const debug = kernel.debug;
const VirtAddr = kernel.mem.VirtAddr;
const usrlib = @import("usrlib");

pub const Table = @import("Table.zig");

pub const map = @import("map.zig");
pub const rawMap = map.rawMap;
pub const rawMapTo = map.rawMapTo;
pub const kernelMapTo = map.kernelMapTo;
pub const kernelMap = map.kernelMap;

pub const page_shift = 12;
pub const page_size = 1 << page_shift;
pub const huge_page_size = page_size*512;

pub const num_layers = 4;

pub const arch = switch (kernel.arch) {
    .riscv => @import("riscv.zig"),
};

/// Permission/Protections for a page
pub const Flags = packed struct {
    read: bool = true,
    write: bool = true,
    execute: bool = false,

    /// Allow user mode programs access
    user: bool = false,

    /// Disable cache and make write-through for MMIO
    no_cache: bool = false,

    /// Don't flush from TLB after switch root table
    global: bool = false,

    pub fn formMemProt(prot: usrlib.MemProt) Flags {
        return .{
            .read = prot.read,
            .write = prot.write,
            .execute = prot.exec,
            .user = true,
        };
    }
};

var init_tables align(page_size) = std.mem.zeroes([3]Table.Entries);

/// Map kernel to higher half memory at 0xffffffffc0000000
pub fn mapToHHM() void {
    init_tables[0][Table.entry_count-1] = .initBranchRaw(@intFromPtr(&init_tables[1]));
    init_tables[1][Table.entry_count-1] = .initBranchRaw(@intFromPtr(&init_tables[2]));

    const kernel_paddr = mem.symbolAddr("kernel_start");

    // addresses of segments relative to start of Image
    const text_end = mem.symbolAddr("text_end") - kernel_paddr;
    const ro_data_end = mem.symbolAddr("ro_data_end") - kernel_paddr;
    const bss_end = mem.symbolAddr("bss_end") - kernel_paddr;

    // use one table of huges pages for mapping
    for (&init_tables[2], 0..) |*entry, i| {
        const flags = if (i*huge_page_size < text_end) 
            Flags{.execute = true, .write = false}
        else if (i*huge_page_size < ro_data_end)
            Flags{.write = false}
        else if (i*huge_page_size < bss_end)
            Flags{}
        else break;

        entry.* = .init(kernel_paddr+i*huge_page_size, flags);
    }
}

/// Create mapping of all physical memory
pub fn initPhysMirror() void {
    init_tables[0][Table.entry_count/2] = .init(0, .{});
    init_tables[0][Table.entry_count/2+1] = .init(0, .{.no_cache = true});
}

/// Clear lower entries and preallocate kernel tables
pub fn initRootEntries() !void {
    const root = Table.getRoot();
    @memset(root.entries[0..Table.entry_count/2], .not_present); 

    // allocate tables for heap,kernel-stacks
    for (2..16) |i| {
        debug.assert(!root.entries[Table.entry_count/2+i].isPresent());
        root.entries[Table.entry_count/2+i] = .initBranch(try Table.alloc());
    }
}

/// Get table used to map the kernel
pub fn getInitRootTable() Table {
    return .{
        .entries = &init_tables[0],
        .addr = @intFromPtr(&init_tables[0])
    };
}

/// Index into a page table
pub const VirtAddrPart = u9;

/// Returns part of virtual address used to index page table at a level
pub fn virtAddrPart(addr: VirtAddr, level: u5) u9 {
    return @truncate(addr >> page_shift >> (level*@bitSizeOf(VirtAddrPart)));
}
