const std = @import("std");
const kernel = @import("kernel");
const mem = kernel.mem;
const gpa = kernel.gpa;
const PhysAddr = kernel.mem.PhysAddr;

/// Address of the DTB provided by the firmware
// this needs to be in .data because bss gets cleared
pub export var dtb_addr: PhysAddr linksection(".data") = undefined;

const Header = extern struct {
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

pub const Error = error{BadDTB};

pub const MemRegion = struct {
    start: mem.PhysAddr,
    end: mem.PhysAddr,
};

// tokens (stored in big endian)
const begin_node = @byteSwap(@as(u32, 1));
const end_node   = @byteSwap(@as(u32, 2));
const property   = @byteSwap(@as(u32, 3));
const nop        = @byteSwap(@as(u32, 4));
const end        = @byteSwap(@as(u32, 9));

const Parser = struct {
    const node_stack_size = 64;

    const NodeInfo = struct {
        address_cells: u32,
        size_cells: u32,
    };

    strings: []u8,
    // current address in tree structure
    ptr: [*]u32,
    // set when calling nextProperty
    last_property_val_ptr: *align(4) anyopaque,
    last_property_len: u32,

    // contains information abount current and parent nodes
    node_stack: [64]NodeInfo,
    node_stack_idx: usize,

    pub fn init(header: *Header) Parser {
        const header_ptr_raw: [*]u8 = @ptrCast(header);

        return .{
            .strings = header_ptr_raw[header.strings_offset..][0..header.strings_size],
            .ptr = @ptrCast(@alignCast(header_ptr_raw + header.struct_offset)),
            .last_property_val_ptr = undefined,
            .last_property_len = undefined,
            .node_stack = undefined,
            .node_stack_idx = 0,
        };
    }

    /// Reads next node and returns it's name 
    /// If the parser is at the end of the child node list returns null
    pub fn nextNode(p: *Parser) !?[]u8 {
        const tk = p.ptr[0];
        p.ptr += 1;
        if (tk == end_node) {
            p.node_stack_idx -= 1;
            return null;
        }
        if (tk != begin_node) return Error.BadDTB;

        const name_ptr: [*:0]u8 = @ptrCast(p.ptr);
        const name_len = std.mem.indexOfSentinel(u8, 0, name_ptr);

        p.ptr += mem.alignUp(name_len+1, 4)/4;

        p.node_stack[p.node_stack_idx] = .{
            .address_cells = 0,
            .size_cells = 0,
        };
        p.node_stack_idx += 1;

        return name_ptr[0..name_len];
    }

    fn curNode(p: *Parser) *NodeInfo {
        return &p.node_stack[p.node_stack_idx-1];
    }

    fn parentNode(p: *Parser) *NodeInfo {
        return &p.node_stack[p.node_stack_idx-2];
    }

    /// Reads next property and returns it's name
    /// If the parser is at the end of property list returns null
    /// Skips certain properties and handles them
    pub fn nextProperty(p: *Parser) !?[]u8 {
        const tk = p.ptr[0];
        if (tk == begin_node or tk == end_node) return null;
        if (tk != property) return Error.BadDTB;
        p.ptr += 1;

        const len = std.mem.bigToNative(u32, p.ptr[0]);
        p.last_property_len = len;
        const name_offset = std.mem.bigToNative(u32, p.ptr[1]);
        p.ptr += 2;

        p.last_property_val_ptr = @ptrCast(p.ptr);
        p.ptr += mem.alignUp(len, 4)/4;

        const name_ptr: [*:0]u8 = @ptrCast(p.strings.ptr + name_offset);
        const name_len = std.mem.indexOfSentinel(u8, 0, name_ptr);
        const name = name_ptr[0..name_len];

        if (std.mem.eql(u8, name, "#address-cells")) {
            p.curNode().address_cells = p.propertyVal(u32);
            return p.nextProperty();
        }

        if (std.mem.eql(u8, name, "#size-cells")) {
            p.curNode().size_cells = p.propertyVal(u32);
            return p.nextProperty();
        }

        return name;
    }

    /// Return value of last read property
    fn propertyVal(p: *Parser, comptime T: type) T {
        const ptr = p.propertyPtr(*T);
        return std.mem.bigToNative(T, ptr.*);
    }

    /// Returns pointer to last read property
    fn propertyPtr(p: *Parser, comptime T: type) T {
        return @ptrCast(p.last_property_val_ptr);
    }

    /// Returns number of address-size pairs in reg propterty
    fn regNumEntries(p: *Parser) u32 {
        return p.last_property_len/(p.parentNode().address_cells + p.parentNode().size_cells)/4;
    }

    /// Returns ith address-size pair of reg propterty
    fn regEntry(p: *Parser, i: usize) struct{usize,usize} {
        const address_cells = p.parentNode().address_cells;
        const size_cells = p.parentNode().size_cells;

        const ptr = p.propertyPtr([*]u32) + i*(address_cells+size_cells);


        const addr = switch (address_cells) {
            1 => ptr[0],
            2 => ptr[0] | (@as(u64, ptr[1]) << 32),
            else => unreachable,
        };

        const size = switch (address_cells) {
            0 => 0,
            1 => ptr[0+address_cells],
            2 => ptr[0+address_cells] | (@as(u64, ptr[1+address_cells]) << 32),
            else => unreachable,
        };

        return .{@byteSwap(addr), @byteSwap(size)};
    }

    pub fn assertNoChildren(p: *Parser) !void {
        if (try p.nextNode() != null) return Error.BadDTB;
    }
};

pub fn parse() !void {
    const header = mem.physToPtr(*Header, dtb_addr);
    std.mem.byteSwapAllFields(Header, header);

    var p = Parser.init(header);

    _ = try p.nextNode();
    try parseRoot(&p);
}

fn parseRoot(p: *Parser) !void {
    while (try p.nextProperty()) |_| {}

    var reserved_regions_buf: [64]MemRegion = undefined;
    var reserved_regions = std.ArrayList(MemRegion).initBuffer(&reserved_regions_buf);

    var regions_buf: [64]MemRegion = undefined;
    var regions = std.ArrayList(MemRegion).initBuffer(&regions_buf);

    while (try p.nextNode()) |name| {
        if (std.mem.eql(u8, name, "reserved-memory")) {
            try parseReservedMemory(p, &reserved_regions);
        } else if (std.mem.eql(u8, name, "chosen")) {
            try parseChosen(p);
        } else if (std.mem.startsWith(u8, name, "memory")) {
            try parseMemory(p, &regions);
        } else {
            try parseUnknown(p);
        }
    }

    try mem.phys.addDTBRegions(&regions, &reserved_regions);
}

fn parseReservedMemory(p: *Parser, out: *std.ArrayList(MemRegion)) !void {
    while (try p.nextProperty()) |_| {}

    while (try p.nextNode()) |_| {
        while (try p.nextProperty()) |name| {
            if (std.mem.eql(u8, name, "reg")) {
                try parseMemoryRegionReg(p, out);
            }
        }

        try p.assertNoChildren();
    }
}

fn parseChosen(p: *Parser) !void {
    while (try p.nextProperty()) |name| {
        if (std.mem.eql(u8, name, "linux,initrd-start")) {
            const ptr = p.propertyPtr(*[8]u8);
            mem.init_paddr = std.mem.readInt(usize, ptr, .big);
        }
    }

    try p.assertNoChildren();
}

fn parseMemory(p: *Parser, out: *std.ArrayList(MemRegion)) !void {
    while (try p.nextProperty()) |name| {
        if (std.mem.eql(u8, name, "reg")) {
            try parseMemoryRegionReg(p, out);
        }
    }

    try p.assertNoChildren();
}

fn parseMemoryRegionReg(p: *Parser, out: *std.ArrayList(MemRegion)) !void {
    for (0..p.regNumEntries()) |i| {
        const addr, const size = p.regEntry(i);
        try out.append(.failing, .{.start = addr, .end = addr+size});
    }
}



/// Parse node and it's children without doing anything
fn parseUnknown(p: *Parser) !void {
    while (try p.nextProperty()) |_| {}
    while (try p.nextNode()) |_| try parseUnknown(p);
}


/// Mmapable file at /dev/dtb
pub const DeviceFile = struct {
    const fs = kernel.fs;
    const File = kernel.fs.File;
    const AddrSpace = kernel.mem.AddrSpace;
    const paging = kernel.mem.paging;
    const Mapping = kernel.mem.AddrSpace.Mapping;

    pub fn init(options: fs.OpenOptions) fs.OpenError!*File {
        if (options.write) return fs.OpenError.ReadOnly;

        const file = try gpa.create(File);
        file.* = .{
            .kind = .file,
            .vtable = &.{
                .map = map,
            },
            .flags = .init(options),
        };
        return file;
    }

    pub fn map(
        _: *File, addr_space: *AddrSpace,
        addr: usize, len: usize, offset: usize, flags: paging.Flags
    ) fs.MapError!Mapping.Backing {
        if (offset != 0) return fs.MapError.InvalidParam;

        kernel.debug.assertAligned(dtb_addr, mem.page_size);

        try addr_space.rawMapTo(addr, dtb_addr, len, flags);

        return .{.fixed_phys = addr};
    }
};
