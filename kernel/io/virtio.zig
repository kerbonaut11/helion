const std = @import("std");
const kernel = @import("kernel");
const mem = kernel.mem;
const io = kernel.io;

pub const Queue = @import("virtio/Queue.zig");
pub const Device = @import("virtio/Device.zig");

pub fn probe(addr: usize) void {
    const device = Device.init(addr) catch |err| {
        std.log.err("bad virtio device: {}", .{err});
        return;
    };

    switch (device.regs.device_id) {
        // no device present
        .invalid => return,
        else => {
            std.log.err("no driver for virtio {} device", .{device.regs.device_id});
            return;
        }
    }
}

