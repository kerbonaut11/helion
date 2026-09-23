const std = @import("helion");
const Elf = std.Elf;
const mem = std.mem;
const Thread = std.Thread;
const virtio = std.driver.virtio;
const FileInfo = std.initrd.FileInfo;
const initrd = @import("initrd.zig");

pub fn spawn(file: FileInfo) !Thread {
    const elf = try Elf.init(initrd.getFileData(file));
    const thread = try spawnThread(elf.header.entry);

    for (elf.segments) |seg| {
        if (seg.type == .LOAD) try loadSegment(thread, file, seg);
    }

    return thread;
}

fn spawnThread(entry: usize) !Thread {
    var args = Thread.NewArgs {
        .entry = entry,
        .new_address_space = true,
    };
    return Thread.initRaw(&args);
}

fn loadSegment(driver: Thread, file: FileInfo, segment: Elf.Segment) !void {
    const flags = segment.flags;

    try mem.sendMem(
        driver,
        segment.vaddr, 
        initrd.getFPtr(anyopaque, file, segment.offset),
        std.mem.alignUp(segment.filesz, mem.page_size),
        .{.read = flags.R, .write = flags.W, .exec = flags.X},
    );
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

    const driver_file = initrd.findFile(driver_name) orelse return error.NoDriver;

    const driver = try spawn(driver_file);

    try std.ipc.send(driver, device.addr);
}
