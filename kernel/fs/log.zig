const kernel = @import("kernel");
const fs = kernel.fs;
const debug = kernel.debug;
const File = kernel.fs.File;
const UserSliceConst = kernel.mem.UserSliceConst;

var instance = File {
    .kind = .file,
    .vtable = &.{
        .write = write,
    },
    .flags = .{.read = true, .write = true}
};

fn write(file: *File, buf: UserSliceConst(u8)) fs.WriteError!usize {
    _ = file;

    for (0..buf.len()) |idx| {
        debug.log_writer.writeByte(try buf.get(idx)) catch {};
    }

    debug.log_writer.flush() catch {};

    return buf.len();
}

/// Get file/tty used for logging
pub fn get() *File {
    return instance.addRef();
}
