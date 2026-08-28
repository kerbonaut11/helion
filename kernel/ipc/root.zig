const kernel = @import("kernel");
const gpa = kernel.gpa;
const debug = kernel.debug;
const Thread = kernel.Thread;

pub fn send(receiver: *Thread) !void {
    if (trySend(receiver)) |_| {
        return;
    } else |err| {
        if (err != error.WouldBlock) return;
    }

    receiver.blocked_sending_lock.aquire();
    try receiver.blocked_sending.push(gpa, Thread.current());
    receiver.blocked_sending_lock.release();

    if (receiver.pinForSwitch(.ready)) {
        receiver.switchTo(.blocked_sending);
    } else {
        @panic("todo run scheduler");
    }
}

fn trySend(receiver: *Thread) !void {
    if (!receiver.changeState(.blocked_receiving, .receiving)) return error.WouldBlock;

    const sender = Thread.current();
    Thread.Regs.copyMessage(sender, &receiver.regs);

    debug.assert(receiver.changeState(.receiving, .ready));
}

pub fn receive() !void {
    if (tryReceive()) |_| {
        return;
    } else |err| {
        if (err != error.WouldBlock) return;
    }

    @panic("todo run scheduler");
}

fn tryReceive() !void {
    const receiver = Thread.current();

    receiver.blocked_sending_lock.aquire();
    defer receiver.blocked_sending_lock.release();

    const sender = receiver.blocked_sending.pop() orelse return error.WouldBlock;

    while (!sender.changeState(.blocked_sending, .sending)) {}

    Thread.Regs.copyMessage(sender, &receiver.regs);

    debug.assert(sender.changeState(.sending, .ready));
}
