const std = @import("std");
const kernel = @import("kernel");
const mem = kernel.mem;

pub const Dev = @import("Dev.zig");

pub const log = @import("log.zig");
pub const path = @import("path.zig");

pub const OpenError = error {
    ReadOnly,
    AccessDenied,
    FileNotFound,
    IsDir,
    IsNotDir,
} || std.mem.Allocator.Error || path.Error;

pub const WriteError = error {
    BadFD,
    NotOpenForWriting,
} || mem.user.AccesError;

pub const ReadError = error {
    BadFD,
    NotOpenForReading,
} || mem.user.AccesError;

pub const MapError = error {
    BadFD,
    InvalidParam,
    NotOpenForReading,
    NotOpenForWriting,
    MapUnsupported,
} || mem.user.AccesError || std.mem.Allocator.Error;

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
