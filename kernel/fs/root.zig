const std = @import("std");

pub const initrd = @import("initrd.zig");

pub const path = @import("path.zig");

pub const OpenError = error {
    ReadOnly,
    AccessDenied,
    FileNotFound,
    IsDir,
    IsNotDir,
} || std.mem.Allocator.Error;

pub const WriteError = error {
    NotOpenForWriting,
};

pub const ReadError = error {
    NotOpenForReading,
};

pub const OpenOptions = packed struct(usize) {
    /// Open file must be a directory or create a directory
    dir: bool,

    /// Create file if not present
    create: bool,

    read: bool,
    write: bool,

    _pad: u60 = 0,
};

pub const File = @import("File.zig");
