const kernel = @import("kernel");
const gpa = kernel.gpa;
const debug = kernel.debug;
const Thread = kernel.Thread;

pub fn send(receiver: *Thread) !void {
    if (try sendNonBlocking(receiver)) return;

    try blockedSend(receiver, false);
}

fn sendNonBlocking(receiver: *Thread) !bool {
    if (!receiver.changeState(.blocked_receiving, .receiving)) return false;

    const sender = Thread.current();
    Thread.Regs.copyMessage(sender, &receiver.regs);

    debug.assert(receiver.changeState(.receiving, .ready));

    return true;
}

pub fn call(receiver: *Thread) !void {
    if (try callNonBlocking(receiver)) return; 

    try blockedSend(receiver, true);
}

fn blockedSend(receiver: *Thread, is_call: bool) !noreturn {
    const sender = Thread.current();

    sender.state_data = .{.blocked_sending = .{.is_call = is_call}};

    receiver.blocked_sending_lock.aquire();
    try receiver.blocked_sending.push(gpa, Thread.current());
    receiver.blocked_sending_lock.release();

    if (receiver.pinForSwitch(.ready)) {
        Thread.switchTo(receiver, .blocked_sending);
    } 

    Thread.schedule.getNextThread(null).switchTo(.blocked_sending);
}

fn callNonBlocking(receiver: *Thread) !bool {
    if (!receiver.changeState(.blocked_receiving, .receiving)) return false;

    const sender = Thread.current();
    Thread.Regs.copyMessage(sender, &receiver.regs);

    sender.state_data = .{.waiting_for_reply = .{.callee = receiver}};
    debug.assert(receiver.pinForSwitch(.receiving));
    receiver.switchTo(.waiting_for_reply);

    return true;
}

pub fn receive() !void {
    if (try receiveNonBlocking()) return;

    Thread.schedule.getNextThread(null).switchTo(.blocked_receiving);
}

fn receiveNonBlocking() !bool {
    const receiver = Thread.current();

    receiver.blocked_sending_lock.aquire();
    defer receiver.blocked_sending_lock.release();

    const sender = receiver.blocked_sending.pop() orelse return false;

    while (!sender.changeState(.blocked_sending, .sending)) {}

    Thread.Regs.copyMessage(sender, &receiver.regs);

    if (sender.state_data.blocked_sending.is_call) {
        sender.state_data = .{.waiting_for_reply = .{.callee = receiver}};
        debug.assert(sender.changeState(.sending, .waiting_for_reply));
    } else {
        debug.assert(sender.changeState(.sending, .ready));
    }

    return true;
}

pub fn reply(caller: *Thread) !void {
    const callee = Thread.current();

    if (!caller.changeState(.waiting_for_reply, .receiving)) return error.UnwantedReply;
    if (callee != caller.state_data.waiting_for_reply.callee) {
        debug.assert(caller.changeState(.receiving, .waiting_for_reply));
        return error.UnwantedReply;
    }

    Thread.Regs.copyMessage(callee, &caller.regs);
    caller.regs.setResult(0);

    debug.assert(caller.changeState(.receiving, .ready));
}
