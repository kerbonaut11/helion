pub const Header = extern struct {
    pub const magic_val = "initrd".*;
    magic: [6]u8 = magic_val,
    num_files: u32,
    init_offset: usize,
    init_size: usize,
    image_size: usize,
};

pub const FileInfo = extern struct {
    name_len: u8,
    name_buf: [32]u8,

    data_size: usize,
    data_offset: usize,

    pub fn name(file: *const FileInfo) []const u8 {
        return file.name_buf[0..file.name_len];
    }
};

