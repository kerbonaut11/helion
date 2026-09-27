const std = @import("helion");
const virtio = std.driver.virtio;

pub const std_options = std.Options{
    .logFn = std.debug.logFn
};
pub const panic = std.debug.default_panic;
pub const driver_name = "virtio_blk";

comptime {_ = std.driver;}

const block_size = 512;

const RequestHeader = extern struct {
    type: enum(u32) {
        read = 0,
        write = 1,
        flush = 4,
        discard = 11,
        write_zeroes = 12
    },
    _pad: u32 = 0,
    block: u64,
    status: u8 = 0xff,
};

const feature_read_only = 1 << 5;
const feature_flush = 1 << 9;
const feature_discard = 1 << 13;
const feature_write_zeroes = 1 << 14;
const supported_features = 
    feature_read_only |
    feature_flush |
    feature_discard | 
    feature_write_zeroes;

const Device = struct {
    const Config = extern struct {
        block_capacity: u64, 
        size_max: u32, 
        segment_max: u32,

        geometry: extern struct {
            cylinders: u16,
            heads: u8,
            sectors: u8,
        },

        block_size: u32,

        topology: extern struct {
            physical_block_log2: u8,
            alignment_offset: u8,
            min_io_size: u16,
            optimal_io_size: u32,
        },

        writeback: bool,
        max_discard_blocks: u32,
        max_discard_segments: u32,
        discard_block_align: u32,
        max_write_zeroes_blocks: u32,
        max_write_zeroes_segments: u32,
        write_zeros_unmaps: bool,
    };

    const num_headers = std.mem.page_size / @sizeOf(RequestHeader);

    virtio: virtio.Device,
    config: *volatile Config,
    queue: virtio.Queue,

    free_headers: std.bit_set.ArrayBitSet(usize, num_headers),
    headers_phys_addr: usize,
    headers: *volatile [num_headers]RequestHeader,

    /// index of last used buffer in used.ring
    last_used_idx: u16,
    
    pub fn init() !Device {
        const virtio_device = try virtio.Device.receive();
        const config = virtio_device.config(Config);

        try virtio_device.setFeatures(0, supported_features);

        const queue = try virtio.Queue.init(std.heap.gpa, virtio_device, 0);

        const headers = try std.mem.map(std.mem.page_size, .{.no_cache = true});

        virtio_device.startDriver();

        return .{
            .virtio = virtio_device,
            .queue = queue,
            .config = config,
            .free_headers = .full,
            .headers_phys_addr = std.mem.virtToPhys(headers),
            .headers = @ptrCast(headers),
            .last_used_idx = 0,
        };
    }

    /// Returns physical address of new header
    fn allocHeader(device: *Device, header: RequestHeader) !usize {
        const idx = device.free_headers.toggleFirstSet() orelse return error.WouldBlock;
        device.headers[idx] = header;
        return device.headers_phys_addr + idx*@sizeOf(RequestHeader);
    }

    fn read(device: *Device, start_block: u64, blocks: u64, buf_paddr: usize) !void {
        try device.transfer(start_block, blocks, buf_paddr, false);
    }

    fn write(device: *Device, start_block: u64, blocks: u64, buf_paddr: usize) !void {
        try device.transfer(start_block, blocks, buf_paddr, true);
    }

    fn transfer(device: *Device, start_block: u64, blocks: u64, buf_paddr: usize, is_write: bool) !void {
        const header_phys_addr = try device.allocHeader(.{
            .type = if (is_write) .write else .read,
            .block = start_block,
        });

        const buffers = [3]virtio.Queue.Buffer{
            .{.phys_addr = header_phys_addr, .len = @offsetOf(RequestHeader, "status"), .writeable = false},
            .{.phys_addr = buf_paddr, .len = @intCast(blocks*block_size), .writeable = !is_write},
            .{.phys_addr = header_phys_addr + @offsetOf(RequestHeader, "status"), .len = @sizeOf(u8), .writeable = true},
        };

        try device.queue.submitNonBlocking(device.virtio, &buffers);
    }
};

pub fn main() !void {
    var device = try Device.init();

    const buf = try std.mem.map(std.mem.page_size, .{});
    _ = try device.read(0, 1, std.mem.virtToPhys(buf));

    std.log.info("{any}", .{device.queue.receiveNonBlocking()});
}

