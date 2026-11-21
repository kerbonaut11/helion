const kernel = @import("kernel");
const Cache = kernel.mem.Cache;
const File = @This();

cache: Cache,

pub fn init() File {
    return .{
        .addr_space = .init(),
        .position = 0,
    };
}
