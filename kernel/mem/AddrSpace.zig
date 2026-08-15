//! Memory of user space process

const std = @import("std");
const kernel = @import("kernel");
const gpa = kernel.gpa;
const RefCount = kernel.RefCount;
const Mutex = kernel.sync.Mutex;
const Table = kernel.mem.paging.Table;
const paging = kernel.mem.paging;
const mem = kernel.mem;
const debug = kernel.debug;
const VirtAddr = kernel.mem.VirtAddr;
const PhysAddr = kernel.mem.PhysAddr;
const AddrSpace = @This();

ref_count: RefCount = .{},
lock: Mutex = .{},
root_table: Table,
regions: Regions,

pub fn init() !*AddrSpace {
    const new_root = try Table.alloc();
    // copy kernel tables
    @memcpy(new_root.entries[Table.entry_count/2..], Table.getRoot().entries[Table.entry_count/2..]);

    const alloc = try gpa.create(AddrSpace);
    alloc.* = .{
        .root_table = new_root,
        .regions = try .init(),
    };
    return alloc;
}

pub const addRef = RefCount.addRefFn(AddrSpace);
pub const releaseRef = RefCount.releaseRefFn(AddrSpace);

pub fn makeCurrent(addr_space: *AddrSpace) void {
    addr_space.root_table.makeRoot();
}

/// Map user space memory to allocated pages
pub fn map(addr_space: *AddrSpace, virt_addr: VirtAddr, len: usize, flags: paging.Flags) !void {
    debug.assert(flags.user);
    debug.assert(!mem.isKernelAddr(virt_addr));

    addr_space.lock.aquire();
    defer addr_space.lock.release();

    try paging.map.rawMap(virt_addr, len, flags);
}

/// Map user space memory to fixed physical address
pub fn mapTo(addr_space: *AddrSpace, virt_addr: VirtAddr, phys_addr: PhysAddr, len: usize, flags: paging.Flags) !void {
    debug.assert(flags.user);
    debug.assert(!mem.isKernelAddr(virt_addr));

    addr_space.lock.aquire();
    defer addr_space.lock.release();

    try paging.map.rawMapTo(virt_addr, phys_addr, len, flags);
}

pub fn mmapFixed(addr_space: *AddrSpace, virt_addr: VirtAddr, len: usize, flags: paging.Flags) !void {
    addr_space.lock.aquire();
    defer addr_space.lock.release();
    try addr_space.mmapFixedLockless(virt_addr, null, len, flags);
}

pub fn mmapFixedTo(addr_space: *AddrSpace, virt_addr: VirtAddr, phys_addr: PhysAddr, len: usize, flags: paging.Flags) !void {
    addr_space.lock.aquire();
    defer addr_space.lock.release();
    try addr_space.mmapFixedLockless(virt_addr, phys_addr, len, flags);
}

fn mmapFixedLockless(addr_space: *AddrSpace, virt_addr: VirtAddr, phys_addr: ?PhysAddr, len: usize, flags: paging.Flags) !void {
    if (len == 0) return;

    var region = addr_space.regions.find(virt_addr);

    if (virt_addr != region.addr) {
        region = try region.split(&addr_space.regions, virt_addr);
    }

    if (region.contains(virt_addr+len)) {
        _ = try region.split(&addr_space.regions, virt_addr+len);
    }

    try region.changeMapping(&addr_space.regions, flags, phys_addr, false);

    const next_phys_addr = if (phys_addr) |paddr| paddr+len else null;
    try addr_space.mmapFixedLockless(virt_addr+region.len, next_phys_addr, len-region.len, flags);
}

pub fn mmap(addr_space: *AddrSpace, len: usize, phys_addr: ?PhysAddr, flags: paging.Flags) !VirtAddr {
    addr_space.lock.aquire();
    defer addr_space.lock.release();

    var free_list_node = addr_space.regions.free_list_head;
    const region: *Region = while (free_list_node) |node| {
        if (node.len >= len) break node;
        free_list_node = node.state.free.next;
    } else return error.OutOfMemory;

    if (region.len != len) {
        _ = try region.split(&addr_space.regions, region.addr+len);
    }

    try region.changeMapping(&addr_space.regions, flags, phys_addr, false);

    return region.addr;
}

const Region = Regions.Node;

/// AVL-Tree of regions
/// There will always be a free or used region for all of the user address space
pub const Regions = struct {
    root: ?*Node = null,

    free_list_head: ?*Node = null,

    /// Mmaped part of memory
    /// Arranged in a binary/AVL tree
    pub const Node = struct {
        pub const State = union(enum) {
            free: struct{
                prev: ?*Node = null,
                next: ?*Node = null
            },
            mapped: paging.Flags,
        };

        /// Page-aligned beginnig of mapping.
        /// The Binary Tree is order by this field.
        addr: VirtAddr,
        len: usize,
        state: State,

        parent: ?*Node,

        /// Left node has a lower address, right a higher
        children: std.EnumArray(Direction, ?*Node) = .initFill(null),

        balance_factor: i8 = 0,

        /// Direction from parent
        fn dir(node: *Node) Direction {
            const parent = node.parent orelse return .right;
            return if (parent.children.get(.left) == node) Direction.left else Direction.right;
        }

        pub fn end(region: *Region) VirtAddr {
            return region.addr + region.len;
        }

        /// Is address in region
        pub fn contains(region: *Region, addr: VirtAddr) bool {
            return addr >= region.addr and addr < region.end();
        }

        /// Splits region at 'addr'
        /// Returns new region at starting at 'addr'
        pub fn split(region: *Node, regions: *Regions, addr: usize) !*Node {
            const new = try regions.insert(addr, region.end()-addr, region.state);
            region.len = addr-region.addr;
            return new;
        }

        /// Check AVL validness for tests
        /// Returns depth of tree
        fn checkAVLValid(node: *Node) i64 {
            const depth_r = if (node.children.get(.right)) |n| n.checkAVLValid() else 0;
            const depth_l = if (node.children.get(.left))  |n| n.checkAVLValid() else 0;
            debug.assertEq(depth_r - depth_l, node.balance_factor);
            if (node.children.get(.right)) |n| debug.assert(n.addr <= node.addr);
            if (node.children.get(.left))  |n| debug.assert(n.addr >= node.addr);
            return @max(depth_l, depth_r)+1;
        }

        fn setChild(node: *Node, direction: Direction, child: ?*Node) void {
            node.children.set(direction, child);
            if (child) |c| c.parent = node;
        }

        /// Make new mapping if free/change mapping
        pub fn changeMapping(region: *Region, regions: *Regions, flags: paging.Flags, phys_addr: ?PhysAddr, allow_override: bool) !void {
            _ = allow_override;
            switch (region.state) {
                .free => {
                    regions.removeFromFreeList(region);
                    if (phys_addr) |paddr| {
                        try paging.map.rawMapTo(region.addr, paddr, region.len, flags);
                    } else {
                        try paging.map.rawMap(region.addr, region.len, flags);
                    }
                },
                .mapped => @panic("todo"),
            }
        }
    };

    pub fn init() !Regions {
        var regions = Regions{};
        _ = try regions.insert(mem.page_size, mem.gib*512, .{.free = .{}});
        return regions;
    }

    fn addToFreeList(regions: *Regions, node: *Node) void {
        if (regions.free_list_head) |head| {
            node.state.free.prev = regions.free_list_head;
            node.state.free.next = head.state.free.next;
            head.state.free.next = node;
        } else {
            regions.free_list_head = node;
        }
    }

    fn removeFromFreeList(regions: *Regions, node: *Node) void {
        if (node.state.free.next) |next| {
            next.state.free.prev = node.state.free.prev;
        }

        if (node.state.free.prev) |prev| {
            prev.state.free.next = node.state.free.next;
        } else {
            regions.root = node.state.free.next;
        }
    }

    /// Find 'Region' containing 'addr'
    pub fn find(regions: *Regions, addr: VirtAddr) *Node {
        var node = regions.root;

        while (node) |n| {
            if (n.contains(addr)) return n;
            const dir = if (n.addr > addr) Direction.right else Direction.left;
            node = n.children.get(dir);
        }

        unreachable;
    }

    pub fn insert(regions: *Regions, addr: VirtAddr, len: usize, state: Node.State) !*Node {
        const new = try gpa.create(Node);
        new.* = .{
            .parent = null,
            .addr = addr,
            .len = len,
            .state = state,
        };

        if (state == .free) regions.addToFreeList(new);

        if (findInstertParent(regions, addr)) |res| {
            const parent, const dir = res;
            new.parent = parent;
            parent.children.set(dir, new);
        } else {
            regions.root = new;
        }

        rebalanceAfterInsertion(regions, new);

        return new;
    }

    /// find parent for new node 
    fn findInstertParent(regions: *Regions, addr: VirtAddr) ?struct{*Node, Direction} {
        var node = regions.root orelse return null;

        while (true) {
            const dir = if (node.addr > addr) Direction.right else Direction.left;
            node = node.children.get(dir) orelse return .{node, dir};
        }
    }

    fn rebalanceAfterInsertion(regions: *Regions, node: *Node) void {
        const parent = node.parent orelse return;
        const dir = node.dir();

        // Would result in +2/-2 balance factor
        if (parent.balance_factor == dir.balanceFactor()) {
            if (node.balance_factor == -dir.balanceFactor()) {
                doubleRotate(regions, parent, dir.inverse());
            } else {
                rotate(regions, parent, dir.inverse());
            }

            return;
        }

        parent.balance_factor += dir.balanceFactor();
        if (parent.balance_factor == 0) return;

        rebalanceAfterInsertion(regions, parent);
    }

    fn rebalanceBeforeDeletion(regions: *Regions, node: *Node) void {
        const parent = node.parent orelse return;
        const dir = node.dir();

        // Would result in +2/-2 balance factor
        if (parent.balance_factor == -dir.balanceFactor()) {
            const sibling = parent.children.get(dir.inverse()).?;
            if (sibling.balance_factor == dir.balanceFactor()) {
                doubleRotate(regions, parent, dir);
            } else {
                rotate(regions, parent, dir);
            }
            return;
        } 

        if (parent.balance_factor == 0) {
            parent.balance_factor = -dir.balanceFactor();
            return;
        }
        parent.balance_factor = 0;

        rebalanceBeforeDeletion(regions, parent);
    }

    fn rotate(regions: *Regions, root: *Node, dir: Direction) void {
        const child = root.children.get(dir.inverse()).?;
        const root_dir = root.dir();

        const middle_child = child.children.get(dir);
        root.children.set(dir.inverse(), middle_child);
        if (middle_child) |c| c.parent = root;

        child.children.set(dir, root);
        child.parent = root.parent;
        root.parent = child;

        if (child.parent) |p| {
            p.children.set(root_dir, child);
        } else {
            regions.root = child;
        }

        if (child.balance_factor == 0) {
            root.balance_factor = -dir.balanceFactor();
            child.balance_factor = dir.balanceFactor();
        } else {
            root.balance_factor = 0;
            child.balance_factor = 0;
        }
    }

    fn doubleRotate(regions: *Regions, root: *Node, dir: Direction) void {
        const child = root.children.get(dir.inverse()).?;
        const child_inner = child.children.get(dir).?;
        const root_dir = root.dir();
        const root_parent = root.parent;

        child.setChild(dir, child_inner.children.get(dir.inverse()));
        child_inner.setChild(dir.inverse(), child);
        root.setChild(dir.inverse(), child_inner.children.get(dir));
        child_inner.setChild(dir, root);

        child_inner.parent = root_parent;
        if (child_inner.parent) |p| {
            p.children.set(root_dir, child_inner);
        } else {
            regions.root = child_inner;
        }

        if (child_inner.balance_factor == 0) {
            root.balance_factor = 0;
            child.balance_factor = 0;
        } else if (child_inner.balance_factor == -dir.balanceFactor()) {
            root.balance_factor = dir.balanceFactor();
            child.balance_factor = 0;
        } else {
            root.balance_factor = 0;
            child.balance_factor = -dir.balanceFactor();
        }

        child_inner.balance_factor = 0;
    }

    const Direction = enum {
        left, right,

        fn inverse(dir: Direction) Direction {
            return if (dir == .left) Direction.right else Direction.left;
        }

        /// Returns balance factor for a node heavy in 'dir'
        fn balanceFactor(dir: Direction) i8 {
            return if (dir == .left) -1 else 1;
        }
    };

    fn debugPrint(node: *Node, depth: u32, dir: Direction) void {
        if (node.children.get(.right)) |r| debugPrint(r, depth+1, .left)
        else debug.log_writer.writeByte('\n') catch {};

        for (0..(depth)*4) |_| _ = debug.log_writer.writeByte(' ') catch {};
        _ = debug.log_writer.print(" {s}--{x:04}:{}\n", .{if (dir == .right) "𜸽" else "𜸛", node.addr, node.balance_factor}) catch {};

        if (node.children.get(.left)) |r| debugPrint(r, depth+1, .right)
        else debug.log_writer.writeByte('\n') catch {};

        _ = debug.log_writer.flush() catch {};
    }
};


pub fn testAVLTree() !void {
    var regions = Regions{.root = null};

    var rand = std.Random.Xoroshiro128.init(5535385);

    for (0..0) |_| {
        _ = try regions.insert(rand.next(), 1, .{.free = .{}});
        _ = regions.root.?.checkAVLValid();
    }

    for (0..128) |i| {
        _ = try regions.insert(i, 1, .{.free = .{}});
        _ = regions.root.?.checkAVLValid();
    }

    for (0..128) |i| {
        _ = try regions.insert(0x1000-i, 1, .{.free = .{}});
        _ = regions.root.?.checkAVLValid();
    }
}
