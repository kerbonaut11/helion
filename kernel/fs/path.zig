const std = @import("std");

pub const max_len = 1024;

pub const sep: u8 = '/';
pub const sep_str: []const u8 = "/";

pub const iterator = Iterator.init;

pub const Error = error{InvalidUTF8};

pub const Component = union(enum) {
    /// parent directory ("..")
    parent,
    /// current directory ("..")
    current,

    name: []const u8,

    pub fn init(raw: []const u8) Component {
        if (std.mem.eql(u8, raw, "..")) return .parent;
        if (std.mem.eql(u8, raw, ".")) return .current;
        return .{.name = raw};
    }
};

/// Iterator over components of path
pub const Iterator = struct {
    path: []const u8,
    idx: usize,

    pub fn init(path: []const u8) Iterator {
        return .{
            .path = path,
            .idx = 0,
        };
    }

    pub fn remaining(it: *Iterator) []const u8 {
        return it.path[it.idx..];
    }

    pub fn next(it: *Iterator) !?Component {
        const component = try it.peekRaw() orelse return null;
        it.idx += @min(component.len+1, it.path.len);
        return Component.init(component);
    }

    /// Returns next component without advanching iterator
    pub fn peek(it: *const Iterator) !?Component {
        return Component.init(try it.peekRaw() orelse return null);
    }

    fn peekRaw(it: *const Iterator) !?[]const u8 {
        if (it.atEnd()) return null;

        const start_idx = it.idx;
        var idx = it.idx;

        while (idx != it.path.len and it.path[idx] != sep ) {
            idx += std.unicode.utf8ByteSequenceLength(it.path[idx]) catch return Error.InvalidUTF8;
            if (idx > it.path.len) return Error.InvalidUTF8;
        }

        return it.path[start_idx..idx];
    }

    /// Return wether more components left
    pub fn atEnd(it: *const Iterator) bool {
        return it.idx == it.path.len;
    }
};
