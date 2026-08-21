const std = @import("std");
const kernel = @import("kernel");
const fs = kernel.fs;
const paging = kernel.mem.paging;
const AddrSpace = kernel.mem.AddrSpace;
const Mapping= kernel.mem.AddrSpace.Mapping;
const VirtAddr = kernel.mem.VirtAddr;
const RefCount = kernel.RefCount;
const Mutex = kernel.sync.Mutex;
const UserSlice = kernel.mem.UserSlice;
const UserSliceConst = kernel.mem.UserSliceConst;
const File = @This();

pub const VTable = struct {
    read:  *const fn(*File, UserSlice(u8)) fs.ReadError!usize = unsupportedRead,
    write: *const fn(*File, UserSliceConst(u8)) fs.WriteError!usize = unsupportedWrite,
    open:  *const fn(*File, path: []const u8, fs.OpenOptions) fs.OpenError!*File = unsupportedOpen,
    map:   *const fn(*File, *AddrSpace, VirtAddr, len: usize, offset: u64, paging.Flags) fs.MapError!Mapping.Backing = unsupportedMMap,
};

pub const Kind = enum {
    file,
    dir
};

kind: Kind,

ref_count: RefCount = .{},
lock: Mutex = .{},

vtable: *const VTable,
offset: u64 = 0,

flags: Flags,

pub const addRef = RefCount.addRefFn(File);
pub const releaseRef = RefCount.releaseRefFn(File);

pub const Flags = packed struct {
    read: bool,
    write: bool,

    pub fn init(options: fs.OpenOptions) Flags {
        return .{
            .read = options.read,
            .write = options.write,
        };
    }
};

/// Close file
pub fn deinit(_: *File) void {
    @panic("todo");
}

pub fn read(file: *File, buf: UserSlice(u8)) fs.ReadError!usize {
    if (!file.flags.read) return fs.ReadError.NotOpenForReading;

    const bytes_read = try file.vtable.read(file, buf);
    file.offset += bytes_read;
    return bytes_read;
}

pub fn write(file: *File, buf: UserSliceConst(u8)) fs.WriteError!usize {
    if (!file.flags.write) return fs.WriteError.NotOpenForWriting;

    const bytes_written = try file.vtable.write(file, buf);
    file.offset += bytes_written;
    return bytes_written;
}

pub fn open(file: *File, path: []const u8, options: fs.OpenOptions) fs.OpenError!*File {
    if (file.kind != .dir) return fs.OpenError.IsNotDir; 

    return try file.vtable.open(file, path, options);
}

pub fn map(file: *File, addr_space: *AddrSpace, addr: VirtAddr, len: usize, offset: u64, flags: paging.Flags) fs.MapError!Mapping.Backing {
    if (flags.read and !file.flags.read) return fs.MapError.NotOpenForReading;
    if (flags.write and !file.flags.write) return fs.MapError.NotOpenForWriting;

    return file.vtable.map(file, addr_space, addr, len, offset, flags);
}

fn unsupportedRead(_: *File, _: UserSlice(u8)) fs.ReadError!usize {
    @panic("this file should never be open for reading");
}


fn unsupportedWrite(_: *File, _: UserSliceConst(u8)) fs.WriteError!usize {
    @panic("this file should never be open for writing");
}

fn unsupportedOpen(_: *File, _: []const u8, _: fs.OpenOptions) fs.OpenError!*fs.File {
    @panic("this is file a file but has kind == .dir");
}

pub fn unsupportedMMap(_: *File, _: *AddrSpace, _: VirtAddr, _: usize, _: u64, _: paging.Flags) fs.MapError!Mapping.Backing {
    return fs.MapError.MapUnsupported;
}
 

/// Upcasts pointer to file to pointer to implementation with field 'interface: File'
pub fn upcast(file: *File, comptime T: type) *T {
    return @fieldParentPtr("interface", file);
}
