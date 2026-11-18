const kernel = @import("kernel");
const RefCount = kernel.RefCount;
const Namespace = kernel.Namespace;
const Object = @This();

const Kind = enum {
    file,
};

ref_count: RefCount = .{},
kind: Kind,
path: []const u8,
namespace: *Namespace,

pub const addRef = RefCount.addRefFn(Object);
pub const releaseRef = RefCount.releaseRefFn(Object);

pub fn add(object: *Object) !void {
    try object.namespace.addObject(object);
}
