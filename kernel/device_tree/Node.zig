const std = @import("std");
const Node = @This();

pub const Property = struct {
    name: []const u8,
    data: []const u8,

    fn get(prop: Property, comptime T: type) T {
        return switch (T) {
            []const u8 => prop.data,
            u32, u64 => std.mem.readVarInt(T, prop.data, .big),

            else => @compileError("invalid property type " ++ @typeName(T))
        };
    }

    pub const Reg = struct {
        addr: usize,
        size: usize,

        pub const Iterator = struct {
            address_cells: u32,
            size_cells: u32,
            bytes: []const u8,
            idx: usize,

            const empty = std.mem.zeroes(Iterator);

            pub fn init(bytes: []const u8, address_cells: u32, size_cells: u32) Iterator {
                // TODO return empty if cells invalid
                return Iterator {
                    .address_cells = address_cells,
                    .size_cells = size_cells,
                    .bytes = bytes,
                    .idx = 0,
                };
            }

            pub fn next(it: *Iterator) ?Reg {
                if (it.idx == it.bytes.len) return null;

                const address_bytes = it.address_cells*@sizeOf(u32);
                const addr = std.mem.readVarInt(usize, it.bytes[it.idx..it.idx+address_bytes], .big);
                it.idx += address_bytes;

                const size_bytes = it.size_cells*@sizeOf(u32);
                const size = std.mem.readVarInt(usize, it.bytes[it.idx..it.idx+size_bytes], .big);
                it.idx += size_bytes;

                return .{.addr = addr, .size = size};
            }
        };
    };
};

name: []const u8,
parent: ?*Node,

children: []*Node,
properties: []Property,

/// Equality that ignores @<address> at the end
pub fn nameEql(node: *const Node, expected: []const u8) bool {
    const at_idx = std.mem.findScalar(u8, node.name, '@') orelse node.name.len;
    return std.mem.eql(u8, node.name[0..at_idx], expected);
}

/// Get direct child with matching name
pub fn getChild(parent: *const Node, name: []const u8) ?*Node {
    for (parent.children) |n| {
        if (n.nameEql(name)) return n;
    }
    return null;
}

pub fn getProperty(node: *const Node, comptime T: type, name: []const u8) ?T {
    for (node.properties) |p| {
        if (std.mem.eql(u8, p.name, name)) return p.get(T);
    }
    return null;
}

pub fn hasProperty(node: *const Node, name: []const u8) bool {
    return node.getProperty([]const u8, name) != null;
}


pub fn getReg(node: *const Node) Property.Reg.Iterator {
    return .init(
        node.getProperty([]const u8, "reg") orelse return .empty,
        node.getParentProperty(u32, "#address-cells") orelse return .empty,
        node.getParentProperty(u32, "#size-cells") orelse return .empty,
    );
}

pub fn getSingleReg(node: *const Node) ?Property.Reg {
    var regs = node.getReg();
    return regs.next();
}

fn getParentProperty(node: *const Node, comptime T: type, name: []const u8) ?T {
    const parent = node.parent orelse return null;
    if (parent.getProperty(T, name)) |x| return x;
    return parent.getParentProperty(T, name);
}

/// Does the compatible property contain "<manufacturer>*,<model>*"
pub fn isCompatible(node: *const Node, manufacturer: []const u8, model: []const u8) bool {
    const raw = node.getProperty([]const u8, "compatible") orelse return false;

    var compatible_models = std.mem.splitScalar(u8, raw, 0);
    while (compatible_models.next()) |compatible_model| {
        // discard manufacturer
        const sep_idx = if (std.mem.findScalar(u8, compatible_model, ',')) |i| i+1 else 0;
        const manufacturer_name = if (sep_idx != 0) compatible_model[0..sep_idx-1] else "";
        const model_name = compatible_model[sep_idx..];

        if (!std.mem.startsWith(u8, model_name, model)) continue;
        if (!std.mem.startsWith(u8, manufacturer_name, manufacturer)) continue;
        return true;
    }

    return false;
}

