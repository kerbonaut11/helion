const std = @import("std");
const kernel = @import("kernel");
const debug = kernel.debug;
const Thread = kernel.Thread;
const device_tree = kernel.device_tree;
const gpa = kernel.gpa;

pub const Id = u32;

pub const Plic = @import("../driver/irq/Plic.zig");

pub const Handler = struct {
    /// Kernel thread that handles this irq
    thread: *Thread,
    data: *anyopaque,
    /// Called before ending the irq
    early: *const fn(*anyopaque) void,
    /// Called after ending the irq
    late: *const fn(*anyopaque) void,

    fn nop(_: *anyopaque) void {}

    pub const Options = struct {
        id: Id,
        data: *anyopaque,
        early: *const fn(*anyopaque) void = nop,
        late: *const fn(*anyopaque) void = nop,
    };
};

pub const Controller = struct {
    pub const VTable = struct {
        /// Acknownledge the irq
        start: *const fn(*Controller) ?Id,
        /// Acknownledge completion of irq
        end: *const fn(*Controller, Id) void,
        enable: *const fn(*Controller, Id, on: bool) void,
    };

    vtable: *const VTable,

    pub fn upcast(base: *Controller, comptime T: type) *T {
        return @fieldParentPtr("controller", base);
    }

    pub fn start(ctlr: *Controller) ?Id {
        return ctlr.vtable.start(ctlr);
    }

    pub fn end(ctlr: *Controller, id: Id) void {
        return ctlr.vtable.end(ctlr, id);
    }

    pub fn enable(ctlr: *Controller, id: Id, on: bool) void {
        return ctlr.vtable.enable(ctlr, id, on);
    }
};

pub var controller: *Controller = undefined;

/// Called by trap handler
pub fn do() void {
    const id = controller.start() orelse return;
    controller.enable(id, false);

    std.log.debug("handling irq {}", .{id});

    const handler = handlers.get(id) orelse {
        std.log.warn("no irq handler for {}", .{id});
        return;
    };
    handler.early(handler.data);

    controller.end(id);

    handler.thread.switch_lock.aquire();
    debug.assert(handler.thread.cpu == null);
    handler.thread.switchTo();
}


var handlers: std.AutoHashMapUnmanaged(Id, Handler) = .empty;

pub fn addHandler(options: Handler.Options) !void {
    const thread = try Thread.init(.{
        .kernel_worker = true,
        .func = threadLoop,
        .wait_state = .suspended,
    });

    const handler = Handler {
        .data = options.data,
        .thread = thread,
        .early = options.early,
        .late = options.late,
    };

    controller.enable(options.id, true);
    try handlers.put(gpa, options.id, handler);
}

/// Loop for IRQ handler thread
fn threadLoop() callconv(.c) void {
    const id, const handler = handlerByThread(Thread.current()).?;

    while (true) {
        handler.late(handler.data);
        controller.enable(id, true);

        Thread.current().wait_state = .suspended;
        Thread.schedule.yield();
    }
}

fn handlerByThread(thread: *Thread) ?struct{Id, Handler} {
    var iter = handlers.iterator();
    while (iter.next()) |h| {
        if (h.value_ptr.thread == thread) return .{h.key_ptr.*, h.value_ptr.*};
    }
    return null;
} 
