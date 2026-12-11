const std = @import("std");
const kernel = @import("kernel");
const VirtAddr = kernel.mem.VirtAddr;
const AddrSpace = kernel.mem.AddrSpace;
const Handle = kernel.Handle;
const Node = kernel.Node;

pub const Format = std.os.helion.FrameBuffer.Format;

pub const FrameBuffer = struct {
    const PresentError = error{Io};
    const MapError = error{OutOfMemory, AlreadyInUse, InvalidUserPtr};

    pub const Vtable = struct {
        present: *const fn(*FrameBuffer) PresentError!void,
        map: *const fn(*FrameBuffer, *AddrSpace) MapError!VirtAddr,
    };

    vtable: *const Vtable,

    format: Format,
    width: u32,
    height: u32,
    /// Bytes per row
    stride: u32,

    node: *Node,

    pub fn upcast(base: *FrameBuffer, comptime T: type) *T {
        return @fieldParentPtr("interface", base);
    }

    pub fn map(frame_buffer: *FrameBuffer, addr_space: *AddrSpace) !VirtAddr {
        return frame_buffer.vtable.map(frame_buffer, addr_space);
    }

    pub fn present(frame_buffer: *FrameBuffer) !void {
        return frame_buffer.vtable.present(frame_buffer);
    }

    pub fn fromHandle(handle: Handle.Id, list: *Handle.List) !*FrameBuffer {
        switch (list.get(handle) orelse return error.InvalidParam) {
            .frame_buffer => |fb| return fb,
            else => return error.InvalidParam,
        }
    }
};

