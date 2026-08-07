const std = @import("std");
const kernel = @import("kernel");
const debug = kernel.debug;
const mem = kernel.mem;
const fs = kernel.fs;
const PhysAddr = kernel.mem.PhysAddr;
const gpa = kernel.gpa;

pub const Header = extern struct {
    const magic_val = "INITRD";
    magic: [6]u8 = magic_val.*,
    root: FileInfo,
};

pub const FileInfo = extern struct {
    kind: enum(u8) {file, dir},

    name_size: u8,
    name_buf: [32]u8,

    /// Offset from Header
    /// Must be page-aligned for files
    data_offset: u32,
    data_size: u32,

    pub fn getName(file: *const FileInfo) []const u8 {
        return file.name_buf[0..file.name_size];
    }

    fn getData(file: *const FileInfo) []const u8 {
        return @as([*]const u8, @ptrCast(header))[file.data_offset..][0..file.data_size];
    }

    fn getDirEntries(file: *const FileInfo) ![]const FileInfo {
        if (file.kind != .dir) return fs.OpenError.IsNotDir;
        return @ptrCast(@alignCast(file.getData()));
    }

    fn findDirEntry(file: *const FileInfo, name: []const u8) fs.OpenError!*const FileInfo {
        for (try file.getDirEntries()) |*entry| {
            if (std.mem.eql(u8, entry.getName(), name)) {
                return entry;
            }
        }

        return fs.OpenError.FileNotFound;
    }

};

pub fn init(addr: PhysAddr) !void {
    paddr = addr;
    header = mem.physToPtr(*const Header, addr);

    if (!std.mem.eql(u8, &header.magic, Header.magic_val)) {
        return error.InvalidInitRD;
    }

    std.log.info("found inital ramdisk at {x}", .{addr});
}

/// Open root of initrd at /boot
pub fn getRoot(options: fs.OpenOptions) fs.OpenError!*fs.File {
    return &(try File.init(&header.root, options)).interface;
}

/// Start of the ram disk
var paddr: PhysAddr = undefined;

var header: *const Header = undefined;

/// fs.File implementation for directories and files
pub const File = struct {
    interface: fs.File,
    info: *const FileInfo,

    const dir_vtable = fs.File.VTable {
        .open = open,
    };

    const file_vtable = fs.File.VTable {
        .read = read,
    };

    pub fn read(interface: *fs.File, buf: []u8) fs.ReadError!usize {
        var file = interface.upcast(File).info;

        const data_left = file.getData()[interface.offset..];
        const bytes_read = @min(data_left.len, buf.len);
        @memcpy(buf[0..bytes_read], data_left[0..bytes_read]);

        return bytes_read;
    }

    pub fn init(info: *const FileInfo, options: fs.OpenOptions) fs.OpenError!*File {
        _ = options;

        const alloc = try gpa.create(File);

        alloc.* = .{
            .interface = .{
                .kind = if (info.kind == .dir) .dir else .file,
                .vtable = if (info.kind == .dir) &dir_vtable else &file_vtable,
                .mode_read = true,
                .mode_write = false,
            },
            .info = info,
        };

        return alloc;
    }

    pub fn open(interface: *fs.File, path: []const u8, options: fs.OpenOptions) fs.OpenError!*fs.File {
        if (options.write or options.create) return fs.OpenError.ReadOnly;

        var file = interface.upcast(File).info;
        var it = fs.path.iterator(path);

        while (try it.next()) |component| {
            switch (component) {
                .parent => @panic("todo"),
                .current => {},
                .name => |name| {
                    file = try file.findDirEntry(name);
                }
            }
        } 

        return &(try File.init(file, options)).interface;
    }
};
