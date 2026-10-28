const std = @import("std");
const kernel = @import("kernel");
const BlockDevice = kernel.BlockDevice;
const PhysAddr = kernel.mem.PhysAddr;

const Request = @This();

pub const Operation = enum {
    read,
    write,
};

pub const Buffer = struct {
    addr: PhysAddr,
    size: usize,
};

op: Operation,

/// First block of this operation in bytes
addr: u64,

/// Physical buffer to read/write to
buffers: []const Buffer,

/// Called upon completion
callback: *const fn (*Request, result: Error!void) void,

block_device: *BlockDevice = undefined,

/// Iterator over buffers and
pub const Iterator = struct {
    const Item = struct {
        num_blocks: usize,
        start_block: usize,
        buf_addr: PhysAddr,
    };

    block_device: *BlockDevice,
    current_addr: u64,
    buffers_left: []const Buffer,

    pub fn next(iter: *Iterator) ?Item {
        if (iter.buffers_left.len == 0) return null;

        const buffer = iter.buffers_left[0];

        const res = Item {
            .start_block = iter.block_device.addrToBlock(iter.current_addr),
            .num_blocks = iter.block_device.addrToBlock(buffer.size),
            .buf_addr = buffer.addr,
        };

        iter.current_addr += buffer.size;
        iter.buffers_left = iter.buffers_left[1..];

        return res;
    }
};

pub const Error = error {IO};

pub fn iterBuffers(request: *Request) Iterator {
    return .{
        .block_device = request.block_device,
        .current_addr = request.addr,
        .buffers_left = request.buffers,
    };
}

pub fn startBlock(request: *Request) u64 {
    return request.block_device.addrToBlock(request.addr);
}

pub fn complete(request: *Request, result: Error!void) void {
    request.callback(request, result);
}
