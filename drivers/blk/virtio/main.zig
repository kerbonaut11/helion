const std = @import("helion");
const virtio = std.driver.virtio;

pub const std_options = std.Options{
    .logFn = std.debug.logFn
};
pub const driver_name = "virtio_blk";

comptime {_ = std.driver;}

fn receiveDevice() !virtio.Device {
    _, const paddr = std.ipc.receive(usize);
    return .init(paddr);
}

pub fn main() !void {
    const device = try receiveDevice();
    std.log.debug("hello virtio {x}", .{device.regs.vendor_id});
}

