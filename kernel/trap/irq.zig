const std = @import("std");
const kernel = @import("kernel");
const device_tree = kernel.device_tree;
const gpa = kernel.gpa;

pub const Id = u32;

pub const Plic = @import("../driver/irq/Plic.zig");

pub const Handler = struct {
    data: *anyopaque,
    func: *const fn(*anyopaque) void,
};

pub const Controller = struct {
    pub const VTable = struct {
        do_irq: *const fn(*Controller) void,
    };

    vtable: *const VTable,

    pub fn upcast(base: *Controller, comptime T: type) *T {
        return @fieldParentPtr("controller", base);
    }
};

pub var controller: *Controller = undefined;

/// Called by trap handler
pub fn do() void {
    controller.vtable.do_irq(controller);
}


var handlers: std.AutoHashMapUnmanaged(Id, Handler) = .empty;

pub fn callHandler(id: Id) void {
    const handler = handlers.get(id) orelse {
        std.log.warn("no irq handler for {}", .{id});
        return;
    };
    handler.func(handler.data);
}

pub fn addHandler(id: Id, handler: Handler) !void {
    try handlers.put(gpa, id, handler);
}

