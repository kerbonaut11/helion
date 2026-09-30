const std = @import("helion");
const mem = std.mem;
const fs = std.fs;
const Header = std.initrd.Header;
const FileInfo = std.initrd.FileInfo;

export var initrd_paddr: usize linksection(".data") = undefined;

const header: *const Header = @ptrFromInt(map_addr);
pub var files: []const FileInfo = undefined;

// fixed mapping start with header
const map_addr = 0x1_0000_0000;
const map_size = 16*1024*1024;

pub fn init() !void {
    try mem.mapFixedTo(@ptrCast(header), initrd_paddr, map_size, .{.write = false});
    if (!std.mem.eql(u8, &header.magic, &Header.magic_val)) return error.InvalidInitrd;

    files.ptr = getMultiPtr(FileInfo, @sizeOf(Header));
    files.len = header.num_files;

    for (files) |file| {
        std.log.debug("file: {s}", .{file.name()});
    }
}

/// returns pointer to data in initrd
pub fn getPtr(comptime T: type, offset: usize) *const T {
    return @ptrFromInt(map_addr + offset);
}

pub fn getMultiPtr(comptime T: type, offset: usize) [*]const T {
    return @ptrCast(getPtr(T, offset));
}

/// returns pointer to data of file in initrd
pub fn getFPtr(comptime T: type, file: FileInfo, offset: usize) *const T {
    return @ptrFromInt(map_addr + file.data_offset + offset);
}

pub fn getFMultiPtr(comptime T: type, file: FileInfo, offset: usize) [*]const T {
    return @ptrCast(getFPtr(T, file, offset));
}

pub fn getFileData(file: FileInfo) []align(mem.page_size) const u8 {
    return @alignCast(getFMultiPtr(u8, file, 0)[0..file.data_size]);
}

pub fn findFile(name: []const u8) ?FileInfo {
    for (files) |file| {
        if (std.mem.eql(u8, file.name(), name)) {
            return file;
        }
    }

    return null;
}

pub var initrd_fs_driver = std.Thread.nil;
pub var root_dir: std.fs.Dir = undefined;

pub fn spawnFsDriver() !void {
    initrd_fs_driver = try std.Thread.spawn(fsDriverMain, .{}, .{});
    root_dir = .driverRoot(initrd_fs_driver);
}

const FsServer = std.fs.Server(File, Dir);

fn fsDriverMain() void {
    var server = FsServer.init(std.heap.gpa) catch unreachable;
    _ = server.addDir(&Dir.instance) catch unreachable;
    server.run();
}

const File = struct {
    info: FileInfo,

    pub fn read(file: *File, offset: u64, buf: []u8) fs.ReadError!usize {
        var data = getFileData(file.info)[offset..];
        data.len = @min(data.len, buf.len);

        @memcpy(buf[0..data.len], data);

        return data.len;
    }

    pub fn write(_: *File, _: u64, _: []const u8) fs.WriteError!usize {
        return error.BadFile;
    }

    pub fn map(file: *File, caller: std.Thread, addr: usize, len: usize, offset: u64, flags: fs.MapOptions) fs.MapError!void {
        const src_addr = map_addr + file.info.data_offset + offset;

        try std.mem.sendMem(
            caller, 
            addr,
            @ptrFromInt(src_addr),
            len,
            flags.toMapFlags(),
        );
    }

    pub fn getSize(file: *File) u64 {
        return file.info.data_size;
    }
};

/// One the root directory exists
const Dir = struct {
    _: void align(8) = {},

    var instance = Dir{};

    pub fn open(dir: *Dir, path: []const u8, options: fs.OpenOptions) fs.OpenError!FsServer.OpenResult {
        const segment, const path_rest = fs.path.splitFirstSegment(path);

        switch (segment) {
            .parent => @panic("todo: initrd mount point"),
            .self => return open(dir, path_rest, options),
            .name => |name| {
                const file_info = findFile(name) orelse {
                    if (options.create and path_rest.len == 0) return fs.OpenError.ReadOnlyFs;
                    return fs.OpenError.FileNotFound;
                }; 

                if (path_rest.len != 0 or options.type == .dir) return fs.OpenError.IsNotDir;
                if (options.write) return fs.OpenError.ReadOnlyFs;

                const file = try std.heap.gpa.create(File);
                file.* = .{.info = file_info};

                return .{.local_file = file};
            }
        }
    }
};
