const kernel = @import("kernel");
const mem = kernel.mem;
const debug = kernel.debug;

pub const virtio = @import("io/virtio.zig");

pub fn getPtr(comptime T: type, phys_addr: mem.PhysAddr) *volatile T {
    return @ptrFromInt(phys_addr+mem.mmio_start);
}

pub fn getMultiPtr(comptime T: type, phys_addr: mem.PhysAddr) [*]volatile T {
    return @ptrCast(getPtr(T, phys_addr));
}
