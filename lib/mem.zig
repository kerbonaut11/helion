const std = @import("std");
const helion = @import("helion");
const syscall = helion.syscall;
const Thread = helion.Thread;

pub const kib = 1024;
pub const mib = 1024*kib;
pub const gib = 1024*mib;
pub const page_size = 0x1000;

pub const heap_start = 4*gib; 
pub const heap_end = 8*gib; 

/// Map caller memory here
pub const server_memory_scratch_start = heap_end; 
pub const server_memory_scratch_size = gib; 
pub const server_memory_scratch_end = server_memory_scratch_start + server_memory_scratch_size; 

/// Flags for mmap
pub const MapFlags = packed struct(usize) {
    read: bool = true,
    write: bool = true,
    exec: bool = false,

    fixed_phys: bool = false,

    /// only used for memshare syscall
    mem_share_dir: enum(u1) {
        send,
        take
    } = @enumFromInt(0),

    _pad: u59 = 0,
};

pub fn map(addr: *const anyopaque, len: usize, flags: MapFlags) !void {
    // TODO assert !flags.fixed_phys
    return syscall.do(syscall.Error!void, .map, .{addr, len, flags});
}

pub fn mapTo(addr: *const anyopaque, phys_addr: usize, len: usize, flags: MapFlags) !void {
    var fixed_flags = flags;
    fixed_flags.fixed_phys = true;
    return syscall.do(syscall.Error!void,  .map, .{addr, len, fixed_flags, phys_addr});
}

/// Maps memory in other addrspace at 'dest_addr' to same memory in current addrspace at 'src_addr'
pub fn sendMem(dest_thread: Thread, dest_addr: usize, src_addr: *const anyopaque, len: usize, flags: MapFlags) !void {
    var fixed_flags = flags;
    fixed_flags.mem_share_dir = .send;
    return syscall.do(syscall.Error!void, .share_mem, .{dest_thread, dest_addr, src_addr, len, fixed_flags});
}

/// Maps memory in current addrspace at 'dest_addr' to same memory in other addrspace at 'src_addr'
pub fn takeMem(src_thread: Thread, dest_addr: *anyopaque, src_addr: usize, len: usize, flags: MapFlags) !void {
    var fixed_flags = flags;
    fixed_flags.mem_share_dir = .take;
    return syscall.do(syscall.Error!void, .share_mem, .{src_thread, dest_addr, src_addr, len, fixed_flags});
}
