const std = @import("std");
const kernel = @import("kernel");
const mem = kernel.mem;
const gpa = kernel.gpa;
const RefCount = kernel.RefCount;
const File = kernel.fs.File;
const Dir = kernel.fs.Dir;
const Stream = kernel.Stream;
const Channel = kernel.Channel;
const FrameBuffer = kernel.video.FrameBuffer;
const Node = @This();
pub const OpenOptions = std.os.helion.OpenOptions;

pub const path_max_size = 4096;

/// Returns first segment of path and the rest, null if empty
pub fn pathFirst(path: []const u8) ?struct{[]const u8, []const u8} {
    const trimed = std.mem.trimStart(u8, path, "/");
    if (trimed.len == 0) return null;
    const split_idx = std.mem.findScalar(u8, trimed, '/') orelse trimed.len;
    return .{trimed[0..split_idx], trimed[split_idx..]};
}

/// Returns last segment of path and the rest, null if empty
pub fn pathLast(path: []const u8) ?struct{[]const u8, []const u8} {
    const trimed = std.mem.trimEnd(u8, path, "/");
    if (trimed.len == 0) return null;
    const split_idx = std.mem.findScalarLast(u8, trimed, '/') orelse return .{path, ""};
    return .{trimed[split_idx+1..], trimed[0..split_idx]};
}

pub fn copyPathFromUser(buf: *[path_max_size]u8, addr: usize, len: usize) ![]const u8 {
    if (len > Node.path_max_size) return error.InvalidParam;
    const path = buf[0..len];
    try mem.user.copyFrom(u8, path, addr, len);
    return path;
}

const Resource = union(enum) {
    none,
    file: *File,
    dir: *Dir,
    frame_buffer: *FrameBuffer,
    stream: *Stream,
    channel: *Channel,
};

path: []const u8,
parent: *Node,
children: std.StringHashMapUnmanaged(*Node) = .empty,

resource: Resource = .none,

pub var root: *Node = undefined;

pub const addRef = RefCount.addRefFn(Node);
pub const releaseRef = RefCount.releaseRefFn(Node);

pub fn initTree() !void {
    root = try gpa.create(Node);
    root.* = .{
        .parent = root,
        .path = "",
    };

    _ = try addAbsolute("drive", .none);
}

pub fn addAbsolute(path: []const u8, resource: Resource) !*Node {
    return root.addChild(path,resource);
}

/// Create node at path if it doesn't exist
pub fn addChild(node: *Node, path: []const u8, resource: Resource) !*Node {
    var current = node;
    var path_left = path;

    while (true) {
        const segment, path_left = pathFirst(path_left) orelse break;

        const put_res = try current.children.getOrPut(gpa, segment);
        if (!put_res.found_existing) {
            put_res.value_ptr.* = try current.initChild(segment);
            put_res.key_ptr.* = pathLast(put_res.value_ptr.*.path).?[0]; // Use end of allocated full path as key
        }

        current = put_res.value_ptr.*;
    }

    if (current.resource != .none) return error.Exists;
    current.resource = resource;

    return current;
}

fn initChild(parent: *Node, name: []const u8) !*Node {
    const child = try gpa.create(Node);
    child.* = .{
        .parent = parent,
        .path = try std.fmt.allocPrint(gpa, "{s}/{s}", .{parent.path, name}),
    };
    return child;
}

/// Get node by path, doesnt handle ./.. segments
pub fn byPath(path: []const u8) ?*Node {
    var current = root;
    var path_left = path;

    while (true) {
        const segment, path_left = pathFirst(path_left) orelse return current;

        current = current.getChild(segment) orelse return null;
    }
}

/// Open for user
pub fn open(node: *Node, path: []const u8, options: OpenOptions) !*Node {
    const segment, const path_rest = pathFirst(path) orelse return node;

    if (std.mem.eql(u8, segment, ".")) return node.open(path_rest, options);
    if (std.mem.eql(u8, segment, "..")) return node.parent.open(path_rest, options);

    // TODO check for creation
    const child = node.getChild(segment) orelse return error.EntryNotFound;

    return child.open(path_rest, options);
}

pub fn getChild(parent: *Node, name: []const u8) ?*Node {
    return parent.children.get(name);
}
