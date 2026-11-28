const std = @import("std");
const kernel = @import("kernel");
const mem = kernel.mem;
const PhysAddr = kernel.mem.PhysAddr;
const io = kernel.io;
const Device = kernel.io.virtio.Device;
const Queue = @This();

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
free_descriptors: std.bit_set.ArrayBitSet(usize, size),

/// number of buffers submitted to device
submitted_buffers: u32,
/// temporary storage for used buffers
buffers: std.ArrayList(Buffer),
/// idx of last received buffer
last_used_idx: u16,

pub fn init(gpa: std.mem.Allocator, device: Device, idx: u32) !Queue {
    const paddr = try mem.allocPage();
    const data = io.getPtr(Data, paddr);
    data.* = std.mem.zeroes(Data);

    device.regs.queue_select = idx;
    if (device.regs.queue_ready != 0) return error.IO;
    if (device.regs.queue_max_size < size) return error.IO;
    device.regs.queue_size = size;

    write64(&device.regs.queue_descriptor_addr, paddr + @offsetOf(Data, "descriptors"));
    write64(&device.regs.queue_available_addr, paddr + @offsetOf(Data, "available"));
    write64(&device.regs.queue_used_addr, paddr + @offsetOf(Data, "used"));

    device.regs.queue_ready = 1;

    return .{
        .idx = idx,
        .data = @ptrCast(data),
        .free_descriptors = .full,
        .submitted_buffers = 0,
        .buffers = try .initCapacity(gpa, 32),
        .last_used_idx = 0,
    };
}

pub const Buffer = struct {
    phys_addr: PhysAddr,
    len: u32,
    writeable: bool,
};

pub fn submit(queue: *Queue, device: Device, buffers: []const Buffer) !void {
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
pub fn receive(queue: *Queue) ?[]const Buffer {
    if (queue.last_used_idx == queue.data.used.idx) return null;

    var descriptor_idx = queue.data.used.ring[queue.last_used_idx].id;

    queue.buffers.clearRetainingCapacity();

    for (0..queue.data.used.ring[queue.last_used_idx].len) |_| {
        const descriptor = queue.data.descriptors[descriptor_idx];

        queue.buffers.appendAssumeCapacity(.{
            .phys_addr = descriptor.addr,
            .len = descriptor.len,
            .writeable = descriptor.flags.writeable,
        });

        if (!descriptor.flags.has_next) break;
        descriptor_idx = descriptor.next;

        queue.free_descriptors.set(descriptor_idx);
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

// write to registers must be 32bit
fn write64(reg: *volatile [2]u32, addr: usize) void {
    reg[0] = @truncate(addr);
    reg[1] = @truncate(addr >> 32);
}


