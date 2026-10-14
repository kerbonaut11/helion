const std = @import("std");
const kernel = @import("kernel");
const PhysAddr = kernel.mem.PhysAddr;

const Request = @This();

const Operation = enum {
    read,
    write,
};

op: Operation,

/// First block of this operation
block: u64,
/// Number of blocks to be operated on
num_blocks: u64,
/// Buffer to read/write to
buf_phys_addr: PhysAddr,

/// Called upon completion
callback: *const fn (*Request, result: Error!void) void,

pub const Error = error {IO};

pub fn complete(request: *Request, result: Error!void) void {
    request.callback(request, result);
}
