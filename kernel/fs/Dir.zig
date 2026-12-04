const kernel = @import("kernel");
const Mutex = kernel.sync.Mutex;
const Node = kernel.Node;
const Dir = @This();

pub const Vtable = struct {
    get_entry: *const fn(*Dir, []const u8) ?*Node = getEntryFailing,
};

lock: Mutex = .{},
vtable: *const Vtable,
node: *Node,

pub fn upcast(base: *Dir, comptime T: type) *T {
    return @fieldParentPtr("interface", base);
}

pub fn getEntry(dir: *Dir, name: []const u8) ?*Node {
    return dir.vtable.get_entry(dir, name) orelse return null;
} 

fn getEntryFailing(_: *Dir, _: []const u8) ?*Node {
    return null;
}

pub fn open(dir: *Dir, options: Node.OpenOptions) !Handle {
    _ = options;
    return .{.dir = dir};
}

pub const Handle = struct {
    dir: *Dir,
};
