const std = @import("helion");
const Elf = std.Elf;
const mem = std.mem;
const Thread = std.Thread;
const virtio = std.driver.virtio;
const FileInfo = std.initrd.FileInfo;
const initrd = @import("initrd.zig");

pub fn spawn(path: []const u8) !Thread {
    return std.process.spawn(.{
        .args = &.{path},
    });
}

pub fn spawnVirtio(paddr: usize) void {
    const device = virtio.Device.init(paddr) catch |err| {
        std.log.warn("failed initialize virtio device at {x}: {}", .{paddr, err});
        return;
    };

    trySpawnVirtio(device) catch |err| {
        std.log.warn("failed to load driver for virtio {s}: {}", .{device.regs.device_id.name(), err});
        return;
    };

    std.log.info("loaded driver for virtio {s}", .{device.regs.device_id.name()});
}

pub fn trySpawnVirtio(device: virtio.Device) !void {
    const driver_name = switch (device.regs.device_id) {
        .block_device => "virtio_blk",
        else => return error.NoDriver,
    };

    const driver = try spawn(driver_name);

    try device.send(driver);
}
