pub const Device = @import("virtio/Device.zig");
pub const Resource = @import("virtio/Resource.zig");
pub const FrameBuffer = @import("virtio/FrameBuffer.zig");

pub const ControlType = enum(u32) {
    get_display_info = 0x100,
    resource_create_2d,
    resource_unref,
    set_scanout,
    resource_flush,
    transfer_to_host_2d,
    resource_attach_backing,

    ok_no_data = 0x1100,
    ok_display_info,
    ok_capset_info,
    ok_capset,
    ok_edid,

    error_unspecified = 0x1200,
    error_oom,
    error_invalid_scanout_id,
    error_invalid_resource_id,
    error_invalid_ctx_id,
    error_invalid_param,

    _,

    pub fn check(t: ControlType) !void {
        return switch (t) {
            .ok_no_data,
            .ok_display_info,
            .ok_capset_info,
            .ok_capset,
            .ok_edid => {},

            .error_oom => error.OutOfMemory,
            .error_invalid_scanout_id => error.InvalidScanout,
            .error_invalid_resource_id => error.InvalidResource,
            .error_invalid_ctx_id => error.InvalidContext,
            .error_invalid_param => error.InvalidParam,

            else => error.Io,
        };
    }

};

pub const Rect = extern struct {
    x: u32 = 0,
    y: u32 = 0,
    width: u32,
    height: u32,
};

pub const Header = extern struct {
    type: ControlType,
    fence_flag: u32 = 0,
    fence_id: u64 = 0,
    ctx_id: u32 = 0,
    _pad: u32 = 0,
};

pub const Mode = extern struct {
    rect: Rect,
    enabled: bool,
    flags: u32,
};

