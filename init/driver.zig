const std = @import("std");
const Header = std.elf.Ehdr;
const Segment = std.elf.Phdr;
const Section = std.elf.Shdr;
const initrd = @import("initrd.zig");
const helion = @import("helion");
const mem = helion.mem;
const Thread = helion.Thread;
const FileInfo = helion.initrd.FileInfo;

pub fn spawn(file: FileInfo) !void {
    const header: *const Header = initrd.getFPtr(Header, file, 0);
    if (!std.mem.eql(u8, header.e_ident[0..4], std.elf.MAGIC)) return error.BadDriver;

    const thread, const addr_space = try spawnThread(header.e_entry);

    _ = thread;

    const segments = getSlice(Segment, file, header.e_phoff, header.e_phnum);

    for (segments) |seg| {
        if (seg.p_type == std.elf.PT_LOAD) try loadSegment(addr_space, file, seg);
    }


}

fn spawnThread(entry: usize) !struct{Thread, mem.AddrSpace} {
    var args = Thread.NewArgs {
        .entry = entry,
        .new_address_space = true,
    };
    return Thread.initRaw(&args);
}

fn loadSegment(addr_space: mem.AddrSpace, file: FileInfo, segment: Segment) !void {
    const flags: std.elf.PF = @bitCast(segment.p_flags);

    try mem.shareMem(
        addr_space,
        segment.p_vaddr, 
        initrd.getFPtr(anyopaque, file, segment.p_offset),
        std.mem.alignForward(usize, segment.p_filesz, mem.page_size),
        .{.read = flags.R, .write = flags.W, .exec = flags.X},
    );
}

fn getSlice(comptime T: type, file: FileInfo, offset: usize, n: usize) []const T {
    const ptr = initrd.getFMultiPtr(T, file, offset);
    return ptr[0..n];
}
