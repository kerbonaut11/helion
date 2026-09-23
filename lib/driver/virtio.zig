const std = @import("helion");
const mem = std.mem;

pub const Device = struct {
    pub const Registers = extern struct {
        magic: u32,
        version: u32,
        device_id: enum(u32) {
            block_device = 2,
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

        device_status: packed struct(u32) {
            acknowledge: bool,
            has_driver: bool,
            driver_ok: bool,
            features_ok: bool,
            _pad0: u28 = 0,
        },
        _pad6: [12]u8,

        queue_descriptor_addr: u64,
        _pad7: [8]u8,
        queue_driver_addr: u64,
        _pad8: [8]u8,
        queue_device_addr: u64,
    };

    comptime {
        //@setEvalBranchQuota(100000000);
        //for (std.meta.fieldNames(Registers)) |name| {
        //    @compileLog(std.fmt.comptimePrint("{s} {x}", .{name, @offsetOf(Registers, name)}));
        //}
    }

    const magic = 0x74726976;
    const version = 2;

    addr: usize,
    regs: *volatile Registers,

    /// Maps device and tells the device is was found
    pub fn init(paddr: usize) !Device {
        const regs = try std.mem.reserveRegion(mem.page_size);
        try mem.mapTo(regs, paddr, mem.page_size, .{.no_cache = true});

        const device = Device{.regs = @ptrCast(regs), .addr = paddr};

        if (device.regs.magic != magic or device.regs.version == version) return error.BadDevice;

        device.regs.device_status.acknowledge = true;

        return device;
    }

    /// Check and set driver features 
    pub fn setFeatures(device: Device, required_features: u32, supported_features: u32) !void {
        const device_features = device.regs.device_features;

        if (required_features & device_features != required_features) return error.DeviceNotSupported;

        device.regs.driver_features = (required_features | supported_features) & device_features;
        device.regs.device_status.features_ok = true;

        if (!device.regs.device_status.features_ok) return error.DeviceNotSupported;
    }
};

const Queue = extern struct {
    const size = 16;

    const Descriptor = extern struct {
        addr: u64,
        len: u32,
        flags: packed struct(u16) {
            has_next: bool,
            write: bool,
            indirect: bool = false,
            _pad0: u13 = 0,
        },
        next: u16,
    };

    const Available = extern struct {
        no_interrupt: u16,
        idx: u16,
        ring: [size]u16,
        used_event: u16,
    };

    const Used = extern struct {
        const Entry = struct {
            id: u32,
            len: u32,
        };

        no_notify: u16,
        idx: u16,
        ring: [size]u16,
        available_event: u16,
    };

    descriptors: [size]Descriptor,
    available: Available,
    used: Used,
};
