const std = @import("std");
const kernel = @import("kernel");
const mem = kernel.mem;
const irq = kernel.trap.irq;
const log = std.log.scoped(.dtb);
const Thread = kernel.Thread;
const PhysAddr = kernel.mem.PhysAddr;

/// Address of the DTB provided by the firmware
// this needs to be in .data because bss gets cleared
pub export var dtb_addr: PhysAddr linksection(".data") = undefined;

const Parser = @import("device_tree/Parser.zig");
pub const Node = @import("device_tree/Node.zig");

pub const Header = extern struct {
    magic: u32,
    total_size: u32,
    struct_offset: u32,
    strings_offset: u32,
    reserved_mem_offset: u32,
    version: u32,
    last_comp_version: u32,
    boot_cpuid_phys: u32,
    strings_size: u32,
    struct_size: u32,
};

pub var root: *Node = undefined;
var buf: [10000]u8 = undefined;

pub fn parse() !void {
    const header = mem.physToPtr(*Header, dtb_addr);
    std.mem.byteSwapAllFields(Header, header);

    var allocator = std.heap.FixedBufferAllocator.init(&buf);

    root = try Parser.parse(header, allocator.allocator());
}


const DtbRegion = struct {
    start: usize,
    end: usize,
};

/// Removes reserved memory from free_regions and adds it to regions
pub fn initMem() !void {
    var free_regions_buf: [64]DtbRegion = undefined;
    var free_regions = std.ArrayList(DtbRegion).initBuffer(&free_regions_buf);

    for (root.children) |n| {
        if (!n.nameEql("memory")) continue;

        var regs = n.getReg();
        while (regs.next()) |reg| {
            try free_regions.appendBounded(.{
                .start = reg.addr,
                .end = reg.addr + reg.size,
            });
        }
    }

    var reserved_regions_buf: [64]DtbRegion = undefined;
    var reserved_regions = std.ArrayList(DtbRegion).initBuffer(&reserved_regions_buf);

    for ((root.getChild("reserved-memory") orelse return error.BadDTB).children) |n| {
        var regs = n.getReg();
        while (regs.next()) |reg| {
            try reserved_regions.appendBounded(.{
                .start = reg.addr,
                .end = reg.addr + reg.size,
            });
        }
    }

    try reserved_regions.append(.failing, .{
        .start = mem.kernel_paddr,
        .end = mem.kernel_paddr + mem.imageSize(),
    });

    var i: usize = 0;
    while (i < free_regions.items.len) {
        defer i += 1;
        const free: *DtbRegion = &free_regions.items[i];

        for (reserved_regions.items) |reserved| {
            if (reserved.start <= free.start) {
                free.start = @max(free.start, reserved.end);
            } else if (reserved.end >= free.end) {
                free.end = @min(free.end, reserved.start);
            } else {
                try free_regions.appendBounded(.{
                    .start = free.start,
                    .end = reserved.start
                });

                free.start = reserved.end;
            }

            free.start = @min(free.start, free.end);
        }

        if (free.start != free.end) mem.phys.addRegion(free.start, free.end-free.start);
    }
}

/// Probe tree for IRQ controller nodes and initalize the device and get clockf requency
pub fn initIrq() !void {
    try initControllerDeviceTree(root);

    const cpus = root.getChild("cpus").?;
    Thread.schedule.tick_freq = cpus.getProperty(u64, "timebase-frequency").?;
}

fn initControllerDeviceTree(node: *Node) !void {
    if (node.hasProperty("interrupt-controller")) {
        if (node.isCompatible("plic")) {
            const base = (node.getSingleReg() orelse return error.BadDTB).addr;
            irq.controller = try irq.Plic.init(base);
        }
    }

    for (node.children) |child| try initControllerDeviceTree(child);
}

