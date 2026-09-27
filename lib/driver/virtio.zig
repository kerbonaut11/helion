const std = @import("helion");
const mem = std.mem;

pub const Device = struct {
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
    regs: *volatile Registers,

    /// Maps device and tells the device is was found
    pub fn init(paddr: usize) !Device {
        const regs = try mem.mapTo(paddr, mem.page_size, .{.no_cache = true});

        const device = Device{.regs = @ptrCast(regs), .addr = paddr};

        if (device.regs.magic != magic or device.regs.version != version) return error.BadDevice;

        device.regs.device_status = std.mem.zeroes(Registers.Status);
        device.regs.device_status.acknowledge = true;

        return device;
    }

    /// Receive from init process
    pub fn receive() !Device {
        _, const paddr = std.ipc.receive(usize);
        return .init(paddr);
    }

    pub fn send(device: Device, thread: std.Thread) !void {
        try std.ipc.send(thread, device.addr);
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
};

pub const Queue = struct {
    /// Queue must fit in single page
    pub const size = 128;

    pub const Data = extern struct {
        const Descriptor = extern struct {
            addr: u64,
            len: u32,
            flags: packed struct(u16) {
                has_next: bool,
                writeable: bool,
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
            const Entry = extern struct {
                id: u32,
                len: u32,
            };

            no_notify: u16,
            idx: u16,
            ring: [size]Entry,
            available_event: u16,
        };

        descriptors: [size]Descriptor,
        available: Available,
        used: Used,
    };

    idx: u32,
    data: *volatile Data,
    free_descriptors: std.bit_set.IntegerBitSet(size),

    /// number of buffers submitted to device
    submitted_buffers: u32,
    /// temporary storage for used buffers
    buffers: std.ArrayList(Buffer),
    /// idx of last received buffer
    last_used_idx: u16,

    gpa: std.mem.Allocator,

    pub fn init(gpa: std.mem.Allocator, device: Device, idx: u32) !Queue {
        const data: *Data = @ptrCast(try std.mem.map(mem.page_size, .{.no_cache = true}));
        data.* = std.mem.zeroes(Data);

        device.regs.queue_select = idx;
        if (device.regs.queue_ready != 0) return error.IO;
        if (device.regs.queue_max_size < size) return error.IO;
        device.regs.queue_size = size;

        const paddr = std.mem.virtToPhys(@ptrCast(data));
        write64(&device.regs.queue_descriptor_addr, paddr + @offsetOf(Data, "descriptors"));
        write64(&device.regs.queue_available_addr, paddr + @offsetOf(Data, "available"));
        write64(&device.regs.queue_used_addr, paddr + @offsetOf(Data, "used"));

        device.regs.queue_ready = 1;

        return .{
            .idx = idx,
            .data = @ptrCast(data),
            .free_descriptors = .full,
            .submitted_buffers = 0,
            .buffers = .empty,
            .last_used_idx = 0,
            .gpa = gpa,
        };
    }

    pub const Buffer = struct {
        phys_addr: usize,
        len: u32,
        writeable: bool,
    };

    pub fn submitNonBlocking(queue: *Queue, device: Device, buffers: []const Buffer) !void {
        if (queue.free_descriptors.count() < buffers.len) return error.WouldBlock;
        if (queue.submitted_buffers >= size-1) return error.WouldBlock;

        var it = std.mem.reverseIterator(buffers);
        var next_desc: ?u16 = null;

        while (it.next()) |buffer| {
            next_desc = queue.addDescriptor(buffer, next_desc);
        }

        queue.data.available.ring[queue.data.available.idx % size] = next_desc.?;
        queue.data.available.idx +%= 1;

        queue.submitted_buffers += 1;

        device.regs.queue_notify = queue.idx;
    }

    /// Receive buffers the device processed
    pub fn receiveNonBlocking(queue: *Queue) ![]const Buffer {
        if (queue.last_used_idx == queue.data.used.idx) return error.WouldBlock;

        var descriptor_idx = queue.data.used.ring[queue.last_used_idx].id;

        queue.buffers.clearRetainingCapacity();

        for (0..queue.data.used.ring[queue.last_used_idx].len) |_| {
            const descriptor = queue.data.descriptors[descriptor_idx];

            try queue.buffers.append(queue.gpa, .{
                .phys_addr = descriptor.addr,
                .len = descriptor.len,
                .writeable = descriptor.flags.writeable,
            });

            if (!descriptor.flags.has_next) break;
            descriptor_idx = descriptor.next;
        }

        queue.last_used_idx +%= 1;

        return queue.buffers.items;
    }

    fn addDescriptor(queue: *Queue, buffer: Buffer, next: ?u16) u16 {
        const idx = queue.allocDescriptor();

        queue.data.descriptors[idx] = .{
            .addr = buffer.phys_addr,
            .len = buffer.len,
            .flags = .{
                .has_next = next != null,
                .writeable = buffer.writeable,
            },
            .next = next orelse undefined,
        };

        return idx;
    }

    fn allocDescriptor(queue: *Queue) u16 {
        return @truncate(queue.free_descriptors.toggleFirstSet().?);
    }
};

// write to registers must be 32bit
fn write64(reg: *volatile [2]u32, addr: usize) void {
    reg[0] = @truncate(addr);
    reg[1] = @truncate(addr >> 32);
}
