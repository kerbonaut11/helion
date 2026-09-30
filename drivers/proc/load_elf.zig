const std = @import("helion");
const mem = std.mem;
const Thread = std.Thread;
const File = std.fs.File;
const elf = std.elf;
const Header = std.elf.Ehdr;
const Segment = std.elf.Phdr;
const Section = std.elf.Shdr;

pub fn load(thread: Thread, file: *File) !void {
    const size = try file.getSize();
    const page_size = mem.alignUp(size, mem.page_size);

    const data_ptr = try mem.reserveRegion(size);
    try file.map(data_ptr, page_size, 0, .{});

    const header: *const Header = @ptrCast(data_ptr);
    if (!std.mem.eql(u8, header.e_ident, elf.MAGIC)) return error.BadExecutable;


    _ = thread;
}
