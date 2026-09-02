const std = @import("std");
const Dir = std.Io.Dir;
const File = std.Io.File;

pub const Header = @import("usrlib/initrd.zig").Header;
pub const FileInfo = @import("usrlib/initrd.zig").FileInfo;

const page_size = 0x1000;

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const gpa = init.arena.allocator();
    var args_it = init.minimal.args.iterate();
    const args = try Args.parse(&args_it, gpa);


    var out_file = try Dir.cwd().createFile(io, args.out_path, .{});
    var out_buf: [512]u8 = undefined;
    var out = out_file.writer(io, &out_buf);

    try writeKernel(io, &out, args.kernel_path);

    const header_pos = out.logicalPos();
    try out.seekTo(header_pos + @sizeOf(Header));
    const files_pos = out.logicalPos();
    try out.seekTo(files_pos + @sizeOf(FileInfo)*args.files.items.len);
    try pageAlign(&out);

    var init_offset: ?u64 = null;
    var init_size: ?u64 = null;

    for (args.files.items, 0..) |file, i| {
        var offset, const size = try writeFile(io, &out, file.path);
        offset -= header_pos;

        try writeFileInfo(&out, files_pos + i*@sizeOf(FileInfo), file.name, offset, size);

        if (std.mem.eql(u8, file.name, "init")) {
            init_offset = offset; 
            init_size = size; 
        }
    }

    const header = Header {
        .num_files = @intCast(args.files.items.len),
        .init_size = std.mem.alignForward(usize, init_size.?, page_size),
        .init_offset = init_offset.?,
        .image_size = try out_file.length(io),
    };
    try out.seekTo(header_pos);
    try out.interface.writeStruct(header, .little);

    try out.flush();
}

fn writeKernel(io: std.Io, out: *File.Writer, path: []const u8) !void {
    const kernel_file = try Dir.cwd().openFile(io, path, .{});
    defer kernel_file.close(io);
    var reader = kernel_file.reader(io, &.{});

    _ = try out.interface.sendFileAll(&reader, .unlimited);

    try pageAlign(out);
}

fn writeFile(io: std.Io, out: *File.Writer, path: []const u8) !struct{u64, u64} {
    const file = try Dir.cwd().openFile(io, path, .{});
    defer file.close(io);
    var reader = file.reader(io, &.{});

    const offset = out.logicalPos();
    const size = try file.length(io);

    _ = try out.interface.sendFileAll(&reader, .unlimited);
    try pageAlign(out);

    return .{offset, size};
}

fn writeFileInfo(out: *File.Writer, info_offset: u64, name: []const u8, offset: u64, size: u64) !void {
    const old_pos = out.logicalPos();

    var info = FileInfo {
        .name_buf = undefined,
        .name_len = @intCast(name.len),
        .data_offset = offset,
        .data_size = size,
    };
    @memcpy(info.name_buf[0..name.len], name);

    try out.seekTo(info_offset);
    try out.interface.writeStruct(info, .little);

    try out.seekTo(old_pos);
}

fn pageAlign(f: *File.Writer) !void {
    try f.seekTo(std.mem.alignForward(u64, f.logicalPos(), page_size));
}

pub const Args = struct {
    const File = struct{
        name: []const u8,
        path: []const u8
    };

    kernel_path: []const u8,
    files: std.ArrayList(Args.File),

    out_path: []const u8, 

    pub fn parse(args: *std.process.Args.Iterator, gpa: std.mem.Allocator) !Args {
        var kernel_path: ?[]const u8 = null;
        var out_path: ?[]const u8 = null;
        var files = std.ArrayList(Args.File).empty;

        while (args.next()) |arg| {
            if (std.mem.eql(u8, arg, "-k")) {
                kernel_path = args.next() orelse return error.ArgNeeded;
            } else if (std.mem.eql(u8, arg, "-o")) {
                out_path = args.next() orelse return error.ArgNeeded;
            } else if (std.mem.eql(u8, arg, "-f")) {
                const file_arg = args.next() orelse return error.ArgNeeded; 
                
                const eql = std.mem.indexOfScalar(u8, file_arg, '=') orelse return error.InvalidArg;

                try files.append(gpa, .{
                    .name = file_arg[0..eql],
                    .path = file_arg[eql+1..],
                });
            }
        }

        return .{
            .kernel_path = kernel_path.?,
            .out_path = out_path.?,
            .files = files,
        };
    }
};
