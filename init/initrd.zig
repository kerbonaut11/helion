const helion = @import("helion");
const mem = helion.mem;
const Header = helion.initrd.Header;

export var initrd_paddr: usize linksection(".data") = undefined;

var header: *Header = @intFromPtr(header);

// fixed mapping start with header
const map_addr = 0x1_0000_0000;
const map_size = 0x1_0000_0000;

pub fn init() void {
}
