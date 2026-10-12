const kernel = @import("kernel");
const mem = kernel.mem;
const debug = kernel.debug;

pub const virtio = @import("io/virtio.zig");

pub fn getPtr(comptime T: type, phys_addr: mem.PhysAddr) *volatile T {
    return @ptrFromInt(phys_addr+mem.mmio_start);
}

pub fn getSlice(comptime T: type, phys_addr: mem.PhysAddr, len: usize) []volatile T {
    return getMultiPtr(T, phys_addr)[0..len];
}

pub fn getMultiPtr(comptime T: type, phys_addr: mem.PhysAddr) [*]volatile T {
    return @ptrCast(getPtr(T, phys_addr));
}
