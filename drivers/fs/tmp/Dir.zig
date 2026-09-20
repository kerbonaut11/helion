const std = @import("helion");
const fs = std.fs;
const gpa = std.heap.gpa;
const Server = @import("main.zig").Server;
const File = @import("File.zig");
const Dir = @This();

const Entry = union(enum) {
    file: *File,
    dir: *Dir,

    fn toOpenResult(entry: Entry) Server.OpenResult {
        return switch (entry) {
            .file => |f| .{.local_file = f},
            .dir => |d| .{.local_dir = d},
        };
    }
};

parent: ?*Dir,
entries: std.StringHashMap(Entry) = .empty,

pub fn init(parent: ?*Dir) !*Dir {
    const dir = try gpa.create(Dir);
    dir.* = .{.parent = parent};
    return dir;
}

pub fn open(base_dir: *Dir, path: []const u8, options: fs.OpenOptions) fs.OpenError!Server.OpenResult {
    var current: Server.OpenResult = .{.local_dir = base_dir};
    var path_rest = path;

    while (true) {
        const segment, path_rest = fs.path.splitFirstSegment(path_rest);

        std.log.debug("{} {s}", .{segment, path_rest});

        switch (segment) {
            .self => {},
            .parent => current = switch (current) {
                .local_dir => |dir| .{.local_dir = dir.parent orelse @panic("TODO: return mount dir")},
                .local_file => |file| .{.local_dir = file.parent},
            },
            .name => |name| {
                const current_dir = switch (current) {
                    .local_dir => |d| d,
                    else => return fs.OpenError.IsNotDir,
                };

                const entry = current_dir.entries.get(name) orelse {
                    if (options.create and path_rest.len == 0) return current_dir.create(path, options);
                    return fs.OpenError.FileNotFound;
                };

                current = entry.toOpenResult();
            }
        }

        if (path_rest.len == 0) {
            switch (options.type) {
                .dir => if (current == .local_file) return fs.OpenError.IsNotDir,
                .file => if (current == .local_dir) return fs.OpenError.IsDir,
                .any => {},
            }
            return current;
        }
    }
}

fn create(dir: *Dir, name: []const u8, options: fs.OpenOptions) !Server.OpenResult {
    const entry: Entry = switch (options.type) {
        .any, .file => .{.file = try File.init(dir)},
        .dir => .{.dir = try Dir.init(dir)},
    };

    try dir.entries.put(gpa, name, entry);

    return entry.toOpenResult();
}
