const std = @import("std");
const kernel = @import("kernel");
const debug = kernel.debug;
pub const Atomic = std.atomic.Value;

pub const Mutex = struct {
    locked: Atomic(bool) = .init(false),

    /// Lock mutex
    pub fn aquire(self: *Mutex) void {
        while (!self.tryAquire()) {
            std.atomic.spinLoopHint();
        }
    }

    /// Try to lock mutex 
    /// return false if it was already locked
    pub fn tryAquire(self: *Mutex) bool {
        return self.locked.cmpxchgStrong(false, true, .seq_cst, .seq_cst) == null;
    }

    /// Unlock mutex
    pub fn release(self: *Mutex) void {
        debug.assert(self.locked.swap(false, .seq_cst));
    }
};

