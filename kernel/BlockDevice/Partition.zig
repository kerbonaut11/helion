const kernel = @import("kernel");
const BlockDevice = kernel.BlockDevice;
const Request = kernel.BlockDevice.Request;
const Thread = kernel.Thread;
const Partition = @This();

block_device: *BlockDevice,
start_block: u64,

pub fn submitNonBlocking(partition: *Partition, request: *Request) !void {
    request.block += partition.start_block;
    try partition.block_device.submitNonBlocking(request);
}

pub fn submit(partition: *Partition, request: *Request) void {
    request.block += partition.start_block;
    try partition.block_device.submit(request);
}

