const std = @import("std");

pub const initrd = @import("initrd.zig");

pub const path = @import("path.zig");

pub const OpenError = error {
    ReadOnly,
    AccessDenied,
    FileNotFound,
    IsDir,
    IsNotDir,
} || std.mem.Allocator.Error || path.Error;

pub const WriteError = error {
    NotOpenForWriting,
};

pub const ReadError = error {
    NotOpenForReading,
};

pub const OpenOptions = packed struct(usize) {
    /// Open file must be a directory or create a directory
    dir: bool = false,

    /// Create file if not present
    create: bool = false,

    read: bool = true,
    write: bool = false,

    _pad: u60 = 0,
};

pub const File = @import("File.zig");
