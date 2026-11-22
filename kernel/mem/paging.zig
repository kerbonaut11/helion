const std = @import("std");
const kernel = @import("kernel");
const mem = kernel.mem;
const debug = kernel.debug;
const PhysAddr = kernel.mem.PhysAddr;
const VirtAddr = kernel.mem.VirtAddr;
const helion = @import("helion");

pub const Table = @import("paging/Table.zig");

pub const map = @import("paging/map.zig");
pub const rawMap = map.rawMap;
pub const rawMapTo = map.rawMapTo;
pub const kernelMapTo = map.kernelMapTo;
pub const kernelMap = map.kernelMap;

pub const page_shift = 12;
pub const page_size = 1 << page_shift;
pub const huge_page_size = page_size*512;

pub const num_levels = 4;
pub const root_level = num_levels-1;

pub const arch = switch (kernel.arch) {
    .riscv => @import("paging/riscv.zig"),
};

/// Permission/Protections for a page
pub const Flags = packed struct {
    pub const none = std.mem.zeroes(Flags);

    read: bool = true,
    write: bool = true,
    execute: bool = false,

    /// Allow user mode programs access
    user: bool = false,

    /// Disable cache and make write-through for MMIO
    no_cache: bool = false,

    /// Don't flush from TLB after switch root table
    global: bool = false,

    pub fn formMapFlags(flags: helion.mem.MapFlags) Flags {
        return .{
            .read = flags.read,
            .write = flags.write,
            .execute = flags.exec,
            .no_cache = flags.no_cache,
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
        if (root.entries[Table.entry_count/2+i].isPresent()) continue;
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

/// Sync TLB
pub const fence = arch.fence;

/// Convert virtual to physical address based on mapping from root 
/// addr can be unaligned
pub fn virtToPhys(root: Table, addr: VirtAddr) ?struct{PhysAddr, Flags} {
    var table = root;
    var level: u2 = root_level;

    while (true) {
        const idx = virtAddrPart(addr, level);
        const entry = table.entries[idx];

        if (entry.getAddr()) |paddr| {
            const mask: usize = switch (level) {
                0 => mem.page_size-1,
                1 => mem.huge_page_size-1,
                else => return null,
            };

            return .{
                (paddr & ~mask) | (addr & mask),
                entry.getFlags()
            };
        }

        if (entry.getTable()) |child_table| {
            table = child_table;
            level -= 1;
            continue;
        }
        return null;
    }
}
