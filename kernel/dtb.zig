const std = @import("std");
const kernel = @import("kernel");
const mem = kernel.mem;
const log = std.log.scoped(.dtb);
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

// tokens (stored in big endian)
const begin_node = @byteSwap(@as(u32, 1));
const end_node   = @byteSwap(@as(u32, 2));
const property   = @byteSwap(@as(u32, 3));
const nop        = @byteSwap(@as(u32, 4));
const end        = @byteSwap(@as(u32, 9));

const Parser = struct {
    const node_stack_size = 64;

    const Cells = struct {
        address: u32,
        size: u32,
    };

    strings: []u8,
    // current address in tree structure
    ptr: [*]const u32,

    gpa: std.mem.Allocator,

    pub fn init(header: *Header, gpa: std.mem.Allocator) Parser {
        const header_ptr_raw: [*]u8 = @ptrCast(header);

        return .{
            .strings = header_ptr_raw[header.strings_offset..][0..header.strings_size],
            .ptr = @ptrCast(@alignCast(header_ptr_raw + header.struct_offset)),
            .gpa = gpa,
        };
    }

    /// Reads next node and returns it's name 
    /// If the parser is at the end of the child node list returns null
    pub fn nextNode(p: *Parser) !?[]const u8 {
        const tk = p.ptr[0];
        p.ptr += 1;
        if (tk == end_node) {
            return null;
        }
        if (tk != begin_node) return Error.BadDTB;

        const name_ptr: [*:0]const u8 = @ptrCast(p.ptr);
        const name_len = std.mem.indexOfSentinel(u8, 0, name_ptr);

        p.ptr += mem.alignUp(name_len+1, 4)/4;

        return name_ptr[0..name_len];
    }

    /// Reads next property and returns it's name and data as bytes
    /// If the parser is at the end of property list returns null
    /// Skips certain properties and handles them
    pub fn nextProperty(p: *Parser) !?struct{[]const u8, []const u8} {
        const tk = p.ptr[0];
        if (tk == begin_node or tk == end_node) return null;
        if (tk != property) return Error.BadDTB;
        p.ptr += 1;

        const len = std.mem.bigToNative(u32, p.ptr[0]);
        const name_offset = std.mem.bigToNative(u32, p.ptr[1]);
        p.ptr += 2;

        const data = @as([*]const u8, @ptrCast(p.ptr))[0..len];
        p.ptr += mem.alignUp(len, 4)/4;

        const name_ptr: [*:0]u8 = @ptrCast(p.strings.ptr + name_offset);
        const name_len = std.mem.indexOfSentinel(u8, 0, name_ptr);
        const name = name_ptr[0..name_len];

        return .{name, data};
    }

    pub fn parse(header: *Header, gpa: std.mem.Allocator) !*Node {
        var parser = Parser.init(header, gpa);
        return (try parser.parseNode(std.mem.zeroes(Cells), null)).?;
    }

    pub fn parseNode(p: *Parser, cells: Cells, parent: ?*Node) !?*Node {
        const name = (try p.nextNode()) orelse return null;

        const data, const new_cells = try p.parseNodeData(name, parent, cells);

        const node = try p.gpa.create(Node);
        node.* = .{ 
            .name = name,
            .data = data,
        };

        while (try p.parseNode(new_cells, node)) |child| {
            node.children.prepend(&child.node);
        }

        return node;
    }

    fn parseNodeData(p: *Parser, node_name: []const u8, parent: ?*Node, cells: Cells) !struct{Node.Data, Cells} {
        const parent_name = if (parent) |x| x.name else "";

        inline for (@typeInfo(Node.Data).@"union".fields) |field| {
            if (comptime std.mem.eql(u8, field.name, "unknown")) continue;

            const matches = if (@hasDecl(field.type, "node_name")) 
                nameEql(node_name, field.type.node_name) 
            else
                nameEql(parent_name, field.type.parent_name);

            if (matches) return p.parseNodeDataVariant(field.name, cells);
        }

        log.warn("unknown node {s}", .{node_name});
        return p.parseNodeDataVariant("unknown", cells);
    }

    fn parseNodeDataVariant(p: *Parser, comptime data_field: []const u8, cells: Cells) !struct{Node.Data, Cells} {
        const T = @FieldType(Node.Data, data_field);
        const type_info = @typeInfo(T).@"struct";

        var new_cells = cells;
        var data = std.mem.zeroInit(T, .{});
        var initialzed_fields = std.StaticBitSet(type_info.fields.len).full;

        inline for (type_info.fields, 0..) |f, i| {
            if (f.default_value_ptr != null) initialzed_fields.set(i); 
        }

        loop: while (try p.nextProperty()) |prop| {
            const name, const bytes = prop;

            if (std.mem.eql(u8, name, "#address-cells")) {
                new_cells.address = std.mem.readInt(u32, @ptrCast(bytes), .big);
                continue;
            } 
            if (std.mem.eql(u8, name, "#size-cells")) {
                new_cells.size = std.mem.readInt(u32, @ptrCast(bytes), .big);
                continue;
            }

            inline for (type_info.fields) |field| {
                var field_name = field.name[0..field.name.len].*;
                std.mem.replaceScalar(u8, &field_name, '_', '-');

                if (std.mem.eql(u8, &field_name, name)) {
                    @field(data, field.name) = try p.getProperty(field.type, bytes, cells);
                    continue :loop;
                }
            }

            if (!std.mem.eql(u8, data_field, "unknown")) log.warn("unknown property: {s}", .{name});
        }

        return .{@unionInit(Node.Data, data_field, data), new_cells};
    }

    fn getProperty(p: *Parser, comptime T: type, bytes: []const u8, cells: Cells) !T {
        return switch (T) {
            []const Node.Data.Reg => try getRegs(p.gpa, bytes, cells),
            u32, u64 => std.mem.readVarInt(T, bytes, .big),

            else => @compileError("invalid property type " ++ @typeName(T))
        };
    }

    fn getRegs(gpa: std.mem.Allocator, bytes: []const u8, cells: Cells) ![]Node.Data.Reg {
        const num_regs = bytes.len / @sizeOf(u32) / (cells.address+cells.size);
        const regs = try gpa.alloc(Node.Data.Reg, num_regs);

        var idx: usize = 0;
        for (regs) |*reg| {
            const address_bytes = cells.address*@sizeOf(u32);
            reg.addr = std.mem.readVarInt(usize, bytes[idx..idx+address_bytes], .big);
            idx += address_bytes;

            const size_bytes = cells.size*@sizeOf(u32);
            reg.size = std.mem.readVarInt(usize, bytes[idx..idx+size_bytes], .big);
            idx += size_bytes;
        }

        return regs;
    }
};

/// Equality that ignores @<address> at the end
pub fn nameEql(name: []const u8, expected: []const u8) bool {
    const at_idx = std.mem.findScalar(u8, name, '@') orelse name.len;
    return std.mem.eql(u8, name[0..at_idx], expected);
}

pub const Node = struct {
    /// Variants specify have parent_name or node_name for parser
    pub const Data = union(enum) {
        pub const Reg = struct {addr: usize, size: usize};

        root: struct {const node_name = "";},
        reserved_mems: struct {const node_name = "reserved-mem";},

        cpus: struct {
            const node_name = "cpus";
            timebase_frequency: u64,
        },

        reserved_mem: struct {
            const parent_name = "reserved-memory";
            reg: []const Reg,
        },
        free_mem: struct {
            const node_name = "memory";
            reg: []const Reg
        },

        unknown: struct {},
    };

    name: []const u8,
    children: std.SinglyLinkedList = .{},
    data: Data,

    /// Linked list of children
    node: std.SinglyLinkedList.Node = .{},

    /// Get direct child with matching name
    pub fn getChild(parent: *Node, name: []const u8) ?*Node {
        var it = parent.iterChildren();
        while (it.next()) |n| {
            if (nameEql(n.name, name)) return n;
        }
        return null;
    }

    const ChildIter = struct {
        node: ?*std.SinglyLinkedList.Node,

        pub fn next(it: *ChildIter) ?*Node {
            const node = it.node orelse return null;
            it.node = node.next;
            return @fieldParentPtr("node", node);
        }
    };

    /// Iterate over all direct children
    pub fn iterChildren(parent: *Node) ChildIter {
        return ChildIter{.node = parent.children.first};
    }
};

pub var root: *Node = undefined;
var buf: [10000]u8 = undefined;

pub fn parse() !void {
    const header = mem.physToPtr(*Header, dtb_addr);
    std.mem.byteSwapAllFields(Header, header);

    var allocator = std.heap.FixedBufferAllocator.init(&buf);

    root = try Parser.parse(header, allocator.allocator());
}
