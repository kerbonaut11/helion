pub const Request  = @import("BlockDevice/Request.zig");
pub const Virtio = @import("driver/blk/virtio/Device.zig");

const BlockDevice = @This();

pub const SubmitError = error {WouldBlock};

const VTable = struct {
    submit_request: *const fn (*BlockDevice, *Request) SubmitError!void,
};

name: []const u8,
vtable: *const VTable,
 
pub fn submit(block_device: *BlockDevice, request: *Request) void {
    while (true) {
        block_device.submitNonBlocking(request) catch continue;
        return;
    }
}

pub fn submitNonBlocking(block_device: *BlockDevice, request: *Request) SubmitError!void {
    try block_device.vtable.submit_request(block_device, request);
}

pub fn upcast(base: *BlockDevice, comptime T: type) *T {
    return @fieldParentPtr("blk", base);
}
