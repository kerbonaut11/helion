const kernel = @import("kernel");
const fs = kernel.fs;
const debug = kernel.debug;
const gpa = kernel.gpa;
const File = kernel.fs.File;
const UserSliceConst = kernel.mem.UserSliceConst;

/// Get file/tty used for logging
pub fn initFile(options: fs.OpenOptions) fs.OpenError!*File {
    if (options.read) return fs.OpenError.AccessDenied;

    const file = try gpa.create(File);
    file.* = .{
        .kind = .file,
        .vtable = &.{
            .write = write,
        },
        .flags = .init(options),
    };

    return file;
}

fn write(file: *File, buf: UserSliceConst(u8)) fs.WriteError!usize {
    _ = file;

    for (0..buf.len()) |idx| {
        debug.log_writer.writeByte(try buf.get(idx)) catch {};
    }

    debug.log_writer.flush() catch {};

    return buf.len();
}
