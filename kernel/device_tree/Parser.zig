const std = @import("std");
const kernel = @import("kernel");
const mem = kernel.mem;
const Header = kernel.device_tree.Header;
const Node = kernel.device_tree.Node;
const Parser = @This();

// tokens (stored in big endian)
const begin_node = @byteSwap(@as(u32, 1));
const end_node   = @byteSwap(@as(u32, 2));
const property   = @byteSwap(@as(u32, 3));
const nop        = @byteSwap(@as(u32, 4));
const end        = @byteSwap(@as(u32, 9));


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
    if (tk != begin_node) return error.BadDTB;

    const name_ptr: [*:0]const u8 = @ptrCast(p.ptr);
    const name_len = std.mem.indexOfSentinel(u8, 0, name_ptr);

    p.ptr += mem.alignUp(name_len+1, 4)/4;

    return name_ptr[0..name_len];
}

/// Reads next property and returns it's name and data as bytes
/// If the parser is at the end of property list returns null
/// Skips certain properties and handles them
pub fn nextProperty(p: *Parser) !?Node.Property {
    const tk = p.ptr[0];
    if (tk == begin_node or tk == end_node) return null;
    if (tk != property) return error.BadDTB;
    p.ptr += 1;

    const len = std.mem.bigToNative(u32, p.ptr[0]);
    const name_offset = std.mem.bigToNative(u32, p.ptr[1]);
    p.ptr += 2;

    const data = @as([*]const u8, @ptrCast(p.ptr))[0..len];
    p.ptr += mem.alignUp(len, 4)/4;

    const name_ptr: [*:0]u8 = @ptrCast(p.strings.ptr + name_offset);
    const name_len = std.mem.indexOfSentinel(u8, 0, name_ptr);
    const name = name_ptr[0..name_len];

    return .{.name = name, .data = data};
}

pub fn parse(header: *Header, gpa: std.mem.Allocator) !*Node {
    var parser = Parser.init(header, gpa);
    return (try parser.parseNode(null)).?;
}

pub fn parseNode(p: *Parser, parent: ?*Node) !?*Node {
    const name = (try p.nextNode()) orelse return null;

    var properties_buf: [32]Node.Property = undefined;
    var properties = std.ArrayList(Node.Property).initBuffer(&properties_buf);

    while (try p.nextProperty()) |prop| {
        try properties.appendBounded(prop);
    }

    const node = try p.gpa.create(Node);
    node.* = .{
        .parent = parent,
        .name = name,
        .children = &.{},
        .properties = try p.gpa.dupe(Node.Property, properties.items),
    };

    var children_buf: [32]*Node = undefined;
    var children = std.ArrayList(*Node).initBuffer(&children_buf);

    while (try p.parseNode(node)) |child| {
        try children.appendBounded(child);
    }

    node.children = try p.gpa.dupe(*Node, children.items);

    return node;
}

