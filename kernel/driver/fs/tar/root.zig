const std = @import("std");
const kernel = @import("kernel");
const gpa = kernel.gpa;
const fs = kernel.fs;
const mem = kernel.mem;
const Frame = kernel.mem.Frame;
const PhysAddr = kernel.mem.PhysAddr;
const Cache = kernel.mem.Cache;
const Partition = kernel.BlockDevice.Partition;
const Node = kernel.Node;

const block_size = 512;

/// Numbers are encoded as ascii octal strings
const Header = extern struct {
    file_name: [100]u8 align(block_size),
    mode: [8]u8,
    owner_id: [8]u8,
    group_id: [8]u8,
    size: [12]u8,
    last_modification_time: [12]u8,
    checksum: [8]u8,
    type: enum(u8) {
        file = '0',
        dir = '5',
        _,
    },
    linked_file: [100]u8,
    magic: [8]u8,
    owner_name: [32]u8,
    group_name: [32]u8,
    /// Replaces unused device number
    block: u64,
    _pad: [8]u8,
    prefix: [155]u8,

    pub fn name(header: *const Header) []const u8 {
        return header.get("file_name");
    }

    pub fn get(header: *const Header, comptime field_name: []const u8) []const u8 {
        const field_data = @field(header, field_name)[0..];
        const idx = std.mem.findScalar(u8, field_data, 0) orelse field_data.len;
        return field_data[0..idx];
    }

    pub fn getNum(header: *const Header, comptime T: type, comptime field_name: []const u8) !T {
        return std.fmt.parseInt(T, header.get(field_name), 8);
    }

    pub fn checkMagic(header: *const Header) bool {
        return std.mem.eql(u8, &header.magic, "ustar  \x00");
    }

    pub fn read(out: *Header, partition: *Partition, block: u64) !void {
        try partition.submitAndWait(.{
            .op = .read,
            .block = block,
            .buffers = &.{.{
                .addr = mem.virtToPhys(out).?,
                .size = block_size,
            }}
        });
        out.block = block;
    }

    fn lessThan(_: void, lhs: Header, rhs: Header) bool {
        return std.mem.lessThan(u8, lhs.name(), rhs.name());
    }
};

pub const File = struct {
    interface: fs.File,

    header: *Header,
    partition: *Partition,

    const vtable = Cache.VTable {
        .read_frame = readFrame
    };

    pub fn init(partition: *Partition, header: *Header) !void {
        const file = try gpa.create(File);
        file.* = .{
            .partition = partition,
            .header = header,
            .interface = .{
                .node = undefined,
                .size = try header.getNum(u64, "size"),
                .cache = .init(&.{
                    .read_frame = readFrame,
                })
            },
        };
        file.interface.node = try Node.addAbsolute(header.name(), .{.file = &file.interface});
    }

    fn readFrame(cache: *Cache, frame: *Frame) !void {
        const file = fs.File.fromCache(cache).upcast(File);
        try file.partition.submitAndWait(.{
            .op = .read,
            .block = file.header.block + 1 + file.partition.bytesToBlock(frame.offset * mem.page_size),
            .buffers = &.{.{
                .addr = frame.physAddr(),
                .size = frame.byteSize(),
            }}
        });
        frame.io_lock.release();
    }
};

pub const Dir = struct {
    interface: fs.Dir,
    header: *Header,

    pub fn init(header: *Header) !void {
        const dir = try gpa.create(Dir);
        dir.* = .{
            .interface = .{
                .vtable = &.{},
                .node = undefined,
            },
            .header = header,
        };
        dir.interface.node = try Node.addAbsolute(header.name(), .{.dir = &dir.interface});
    }
};

fn initItem(partition: *Partition, header: *Header) !void {
    return switch (header.type) {
        .dir => Dir.init(header),
        .file => File.init(partition, header),
        else => error.BadFile,
    };
}

pub fn init(partition: *Partition, first_page: PhysAddr) !void {
    const first_header = mem.physToPtr(*const Header, first_page);
    if (!first_header.checkMagic()) return error.BadMagic;

    try partition.setBlockSize(block_size);

    try scanFiles(partition);
}

fn scanFiles(partition: *Partition) !void {
    var current_block: u64 = 0;
    var files = std.ArrayList(Header).empty;

    while (current_block < partition.block_capacity) {
        try files.append(gpa, undefined);
        const header = files.lastPtr().?;
        try Header.read(header, partition, current_block);

        if (!header.checkMagic()) {
            _ = files.pop();
            break;
        }

        current_block += mem.divCeil(try header.getNum(u64, "size"), block_size) + 1;
    }

    // Sort by path, so directories are followed by their entries
    std.mem.sort(Header, files.items, {}, Header.lessThan);

    for (files.items) |*header| {
        try initItem(partition, header);
    }
}
