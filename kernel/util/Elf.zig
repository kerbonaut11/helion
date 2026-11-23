const std = @import("std");
const kernel = @import("kernel");
const gpa = kernel.gpa;
const mem = kernel.mem;
const File = kernel.fs.File;
const VirtAddr = kernel.mem.VirtAddr;
const AddrSpace = kernel.mem.AddrSpace;
const Elf = @This();

pub const Header = std.elf.Elf64.Ehdr;
pub const Section = std.elf.Elf64.Shdr;
pub const Segment = std.elf.Elf64.Phdr;
pub const Symbol = std.elf.Elf64.Sym;

file: *File,
header: Header,
arena: std.heap.ArenaAllocator,

segments: []const Segment,

const native_machine: std.elf.EM = switch (@import("builtin").cpu.arch) {
    .riscv64 => .RISCV,
    else => unreachable,
};


pub fn init(file: *File) !Elf {
    var elf: Elf = undefined;
    elf.file = file;
    elf.arena = .init(gpa);

    try file.readKernel(0, std.mem.asBytes(&elf.header));

    if (!std.mem.eql(u8, &elf.header.ident.magic, std.elf.MAGIC)) return error.BadExecutable;
    if (elf.header.machine != native_machine) return error.BadExecutable;

    elf.segments = try elf.readSlice(Segment, elf.header.phoff, elf.header.phnum, elf.header.phentsize);

    return elf;
}

/// Load elf into (locked) address space
pub fn load(elf: Elf, addr_space: *AddrSpace) !void {
    for (elf.segments) |seg| {
        if (seg.type == .LOAD) try elf.loadSegment(addr_space, seg);
    }
}

/// Highest address of a loaded segment
/// All addresses higher than this are free to be used
pub fn maxAddr(elf: Elf) VirtAddr {
    var max: VirtAddr = 0;
    for (elf.segments) |seg| {
        if (seg.type == .LOAD) max = @max(max, seg.vaddr + seg.memsz);
    }
    return mem.alignToNextPage(max);
}

fn loadSegment(elf: Elf, addr_space: *AddrSpace, segment: Segment) !void {
    // Don't allow partially unititialized segments
    if (segment.filesz != 0 and segment.filesz != segment.memsz) return error.BadExecutable;
    // Segment must be page aligned
    if (!mem.isPageAligned(segment.vaddr) or !mem.isPageAligned(segment.offset)) return error.BadExecutable;

    _ = try addr_space.mmap(.{
        .addr = segment.vaddr,
        .size = mem.alignToNextPage(segment.memsz),
        .flags = .{
            .read = segment.flags.R,
            .write = segment.flags.W,
            .exec = segment.flags.X,
            .fixed = true,
        },
        .backing = 
            if (segment.filesz == 0) .anonymous 
            else .{.file = .{.file = elf.file, .offset = segment.offset / mem.page_size}},
    });
}

fn readSlice(elf: *Elf, comptime T: type, offset: u64, n: usize, entry_size: usize) ![]const T {
    const out = try elf.arena.allocator().alloc(T, n);

    for (out, 0..) |*out_entry, i| {
        try elf.file.readKernel(offset + i*entry_size, std.mem.asBytes(out_entry));
    }

    return out;
}
