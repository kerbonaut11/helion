const std = @import("std");
const kernel = @import("kernel");
const mem = kernel.mem;
const io = kernel.io;
const irq = kernel.trap.irq;
const Queue = kernel.io.virtio.Queue;
const Device = @This();

pub const Registers = extern struct {
    pub const Status = packed struct(u32) {
        acknowledge: bool,
        has_driver: bool,
        driver_ok: bool,
        features_ok: bool,
        _pad0: u2 = 0,
        needs_reset: bool,
        failed: bool,
        _pad1: u24 = 0,
    };

    magic: u32,
    version: u32,
    device_id: enum(u32) {
        invalid = 0,
        blk = 2,
        gpu = 16,
        _,

        pub fn name(id: @This()) []const u8 {
            return switch (id) {
                else => @tagName(id),
                _ => "UNKNOW"
            };
        }
    },
    vendor_id: u32,

    device_features: u32,
    device_feature_select: u32,
    _pad0: [8]u8,
    driver_features: u32,
    driver_feature_select: u32,
    _pad1: [8]u8,

    queue_select: u32,
    queue_max_size: u32,
    queue_size: u32,
    _pad2: [8]u8,
    queue_ready: u32,
    _pad3: [8]u8,
    queue_notify: u32,
    _pad4: [12]u8,

    interrupt_status: u32,
    interrupt_acknowledge: u32,
    _pad5: [8]u8,

    device_status: Status,
    _pad6: [12]u8,

    queue_descriptor_addr: [2]u32,
    _pad7: [8]u8,
    queue_available_addr: [2]u32,
    _pad8: [8]u8,
    queue_used_addr: [2]u32,
};

const magic = 0x74726976;
const version = 2;

addr: usize,
irq_id: u32,
regs: *volatile Registers,

/// Maps device and tells the device is was found
pub fn init(paddr: usize, irq_id: irq.Id) !Device {
    const regs = io.getPtr(Device, paddr);

    const device = Device{
        .addr = paddr,
        .irq_id = irq_id,
        .regs = @ptrCast(regs),
    };

    if (device.regs.magic != magic or device.regs.version != version) return error.BadDevice;

    device.regs.device_status = std.mem.zeroes(Registers.Status);
    device.regs.device_status.acknowledge = true;

    return device;
}

/// Check and set driver features 
pub fn setFeatures(device: Device, required_features: u32, supported_features: u32) !void {
    const device_features = device.regs.device_features;

    device.regs.device_status.has_driver = true;

    if (required_features & device_features != required_features) return error.DeviceNotSupported;

    device.regs.driver_features = (required_features | supported_features) & device_features;
    device.regs.device_status.features_ok = true;

    if (!device.regs.device_status.features_ok) return error.DeviceNotSupported;
}

pub fn startDriver(device: Device) void {
    device.regs.device_status.driver_ok = true;
}

pub fn config(device: Device, comptime T: type) *volatile T {
    return @ptrFromInt(@intFromPtr(device.regs) + 0x100);
} 

pub fn setIRQHandler(device: Device, handler: irq.Handler) !void {
    try irq.addHandler(device.irq_id, handler);
}
