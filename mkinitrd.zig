const std = @import("std");
const Dir = std.Io.Dir;
const File = std.Io.File;
const initrd = @import("kernel/fs/initrd.zig");
const Header = initrd.Header;
const FileInfo = initrd.FileInfo;


pub fn main(init: std.process.Init) !void {
    const io = init.io;
    var args = init.minimal.args.iterate();

    const prog_name = args.next().?;

    var out_file_name: ?[]const u8 = null;
    var in_dir_name: ?[]const u8 = null;

    while (args.next()) |arg| {
        if (std.mem.eql(u8, arg, "-o")) {
            out_file_name = args.next() orelse usage(prog_name);
        } else {
            if (in_dir_name != null) usage(prog_name);
            in_dir_name = arg;
        }
    }

    if (out_file_name == null or in_dir_name == null) usage(prog_name);

    const out = try Dir.cwd().createFile(io, out_file_name.?, .{});
    defer out.close(io);
    var out_buf: [128]u8 = undefined;
    var out_writer = out.writer(io, &out_buf);

    const in_dir = try Dir.cwd().openDir(io, in_dir_name.?, .{.iterate = true});

    try out_writer.seekTo(@sizeOf(Header));
    const root = try writeDir(io, init.arena.allocator(), &out_writer, in_dir);

    const header = Header {
        .root = root,
    };

    try out_writer.seekTo(0);
    try out_writer.interface.writeStruct(header, .little);
    try out_writer.flush();
}

fn writeDir(io: std.Io, gpa: std.mem.Allocator, out: *File.Writer, dir: Dir) !FileInfo {
    var iter = dir.iterate();

    var entries: std.ArrayList(FileInfo) = .empty;

    while (try iter.next(io)) |entry| {
        var dir_entry = switch (entry.kind) {
            .file => try writeFile(io, out, try dir.openFile(io, entry.name, .{})),
            .directory => try writeDir(io, gpa, out, try dir.openDir(io, entry.name, .{})),
            else => unreachable,
        };

        @memcpy(dir_entry.name_buf[0..entry.name.len], entry.name);
        dir_entry.name_size = @intCast(entry.name.len);

        try entries.append(gpa, dir_entry);
    }

    try out.seekTo(std.mem.alignForward(usize, out.logicalPos(), @alignOf(FileInfo)));
    const offset = out.logicalPos();
    try out.interface.writeAll(std.mem.sliceAsBytes(entries.items));

    return .{
        .kind = .dir,
        .data_offset = @intCast(offset),
        .data_size = @intCast(entries.items.len*@sizeOf(FileInfo)),
        .name_buf = undefined,
        .name_size = undefined,
    };
}

fn writeFile(io: std.Io, out: *File.Writer, file: File) !FileInfo {
    // align to page size
    try out.seekTo(std.mem.alignForward(usize, out.logicalPos(), 0x1000));

    var buf: [128]u8 = undefined;
    var reader = file.reader(io, &buf);

    const offset = out.logicalPos();
    const size = try out.interface.sendFileAll(&reader, .unlimited);

    return .{
        .kind = .file,
        .data_offset = @intCast(offset),
        .data_size = @intCast(size),
        .name_size = undefined,
        .name_buf = undefined
    };
}

fn usage(prog_name: []const u8) noreturn {
    std.debug.print(
        \\usage {s}: [OPTIONS] IMAGE
        \\  -o FILE
        \\      output to FILE
    , .{prog_name});
    std.process.exit(1);
}
