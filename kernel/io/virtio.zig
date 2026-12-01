const std = @import("std");
const kernel = @import("kernel");
const mem = kernel.mem;
const io = kernel.io;

pub const Queue = @import("virtio/Queue.zig");
pub const Device = @import("virtio/Device.zig");
pub const gpu = @import("../driver/video/virtio.zig");

pub fn probe(paddr: usize, irq_id: u32) void {
    const device = Device.init(paddr, irq_id) catch |err| {
        std.log.err("bad virtio device: {}", .{err});
        return;
    };

    (switch (device.regs.device_id) {
        // no device present
        .invalid => return,
        .blk => kernel.BlockDevice.Virtio.init(device),
        .gpu => gpu.Device.init(device),
        else => error.NoDriver,
    }) catch |err| {
        std.log.err("can't initialize virtio {} device: {}", .{device.regs.device_id, err});
    };

}

