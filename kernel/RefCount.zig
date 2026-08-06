const std = @import("std");
const kernel = @import("kernel");
const debug = kernel.debug;
const Atomic = kernel.sync.Atomic;
const RefCount = @This();

count: Atomic(u32) = .init(1),

/// Generates a function to to increment refcount of a struct T with ref_count: RefCount and returns self
pub fn addRefFn(comptime T: type) fn (*T) *T {
    return struct {
        fn addRef(ref: *T) *T {
            ref.ref_count.inc();
            return ref;
        }
    }.addRef;
}

/// Generates a function to to decrement refcount of a struct T with ref_count: RefCount 
/// Calls T.deinit if there are no more refrences
pub fn releaseRefFn(comptime T: type) fn(*T) void {
    return struct {
        fn release(ref: *T) void {
            if (ref.ref_count.dec()) {
                ref.deinit();
            }
        }
    }.release;
}

fn inc(self: *RefCount) void {
    debug.assert(self.count.fetchAdd(1, .monotonic) != 0);
}

fn dec(self: *RefCount) bool {
    return self.count.fetchSub(1, .monotonic) == 1;
}
