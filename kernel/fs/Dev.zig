//! /dev directory

const std = @import("std");
const kernel = @import("kernel");
const gpa = kernel.gpa;
const fs = kernel.fs;
const File = kernel.fs.File;
const Dev = @This();

pub fn init(options: fs.OpenOptions) fs.OpenError!*File {
    if (options.write) return fs.OpenError.ReadOnly;

    const file = try gpa.create(File);
    file.* = .{
        .kind = .dir,
        .vtable = &.{
            .open = open,
        },
        .flags = .init(options),
    };
    return file;
}

pub fn open(_: *File, path: []const u8, options: fs.OpenOptions) fs.OpenError!*File {
    var it = fs.path.iterator(path);

    const name = get_component: while (true) {
        const component = (try it.next()) orelse {
            return Dev.init(options);
        };

        switch (component) {
            .name => |name| break :get_component name,
            .current => continue :get_component,
            .parent => @panic("todo"),
        }
    };
    
    if (std.mem.eql(u8, name, "dtb")) {
        if (!it.atEnd()) return fs.OpenError.IsNotDir;

        return kernel.dtb.DeviceFile.init(options);
    }

    return fs.OpenError.FileNotFound;
}
