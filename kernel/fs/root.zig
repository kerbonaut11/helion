const std = @import("std");

pub const WriteError = error {
    NotOpenForWriting,
};

pub const ReadError = error {
    NotOpenForReading,
};

pub const File = @import("File.zig");
