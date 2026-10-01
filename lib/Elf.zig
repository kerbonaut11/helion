const std = @import("helion");
const mem = std.mem;
pub const Elf = @This();
const std_elf = @import("std").elf;
pub const Header = std_elf.Elf64.Ehdr;
pub const Section = std_elf.Elf64.Shdr;
pub const Segment = std_elf.Elf64.Phdr;
pub const Symbol = std_elf.Elf64.Sym;

pub const pt_load = std_elf.PT_LOAD;

pub const LoadError = error {BadExecutable, NotExecutable, Unsupported};

data: []align(mem.page_size) const u8,
header: *const Header,
sections: []const Section,
segments: []const Segment,
symbols: []const Symbol,
section_strs: []const u8,
strs: []const u8,

const native_machine: std_elf.EM = switch (@import("builtin").cpu.arch) {
    .riscv64 => .RISCV,
    else => unreachable,
};

pub fn assertEntrySize(comptime T: type, size: usize) !void {
    if (size != @sizeOf(T)) return error.BadExecutable;
}

fn getSliceBytesLen(elf: Elf, comptime T: type, offset: usize, bytes: usize) ![]const T {
    if (offset+bytes > elf.data.len) return error.BadExecutable;
    return @ptrCast(@alignCast(elf.data[offset..offset+bytes]));
}

pub fn getSlice(elf: Elf, comptime T: type, offset: usize, num: usize) ![]const T {
    return getSliceBytesLen(elf, T, offset, @sizeOf(T)*num);
}

fn getStr(strtab: []const u8, offset: u32) ![:0]const u8 {
    const slice = strtab[offset..];
    const len = std.mem.indexOfScalar(u8, slice, 0) orelse return error.BadExecutable;
    return slice[0..len :0];
}

pub fn initFile(file: std.fs.File) !Elf {
    const file_size = try file.getSize();
    const data_ptr = try file.map(file_size, 0, .{.exec = true});
    return try std.Elf.initBuffer(@as([*]align(mem.page_size) u8, @ptrCast(data_ptr))[0..file_size]);
}

pub fn initBuffer(data: []align(mem.page_size) const u8) LoadError!Elf {
    var elf: Elf = undefined;

    elf.data = data;
    elf.header = @ptrCast(data.ptr);

    if (!std.mem.eql(u8, elf.header.ident[0..4], std_elf.MAGIC)) return error.NotExecutable;

    if (elf.header.shnum != 0) try assertEntrySize(Section, elf.header.shentsize);
    if (elf.header.phnum != 0) try assertEntrySize(Segment, elf.header.phentsize);
    
    if (elf.header.machine != native_machine) return error.Unsupported;

    elf.sections = try elf.getSlice(Section, elf.header.shoff, elf.header.shnum);
    elf.segments = try elf.getSlice(Segment, elf.header.phoff, elf.header.phnum);

    const section_strs_section = elf.sections[elf.header.shstrndx];
    elf.section_strs = try elf.getSlice(u8, section_strs_section.offset, section_strs_section.size);

    elf.strs = for (elf.sections, 0..) |section, i| {
        if (section.type == .STRTAB and i != elf.header.shstrndx) {
            break try elf.getSlice(u8, section.offset, section.size);
        }
    } else return error.BadExecutable;

    elf.symbols = for (elf.sections) |section| {
        if (section.type == .SYMTAB) {
            break try elf.sectionElements(Symbol, section);
        }
    } else &.{};

    return elf;
}

pub fn sectionName(elf: Elf, section: Section) ![:0]const u8 {
    return getStr(elf.section_strs, section.name);
}

pub fn sectionIdxByName(elf: Elf, name: []const u8) !?u16 {
    for (elf.sections, 0..) |section, i| {
        if (std.mem.eql(u8, name, try elf.sectionName(section))) return @intCast(i);
    }

    return null;
}

pub fn sectionByName(elf: Elf, name: []const u8) !?Section {
    const idx = (try elf.sectionIdxByName(name)) orelse return null;
    return elf.sections[idx];
}

pub fn symbolName(elf: Elf, symbol: Symbol) ![:0]const u8 {
    return getStr(elf.strs, symbol.name);
}

pub fn sectionElements(elf: Elf, comptime T: type, section: Section) ![]const T {
    try assertEntrySize(T, section.entsize);
    return elf.getSliceBytesLen(T, section.offset, section.size);
}

