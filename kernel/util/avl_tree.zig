const std = @import("std");
const kernel = @import("kernel");
const debug = kernel.debug;
const mem = kernel.mem;

pub fn AVLTree(
    comptime T: type,
    comptime K: type,
    comptime compare: fn(K, T) std.math.Order,
) type { return struct {
    const Tree = @This();

    gpa: std.mem.Allocator,
    root: ?*Node = null,

    /// Mmaped part of memory
    /// Arranged in a binary/AVL tree
    pub const Node = struct {
        val: T,

        parent: ?*Node,

        /// Left node has a lower address, right a higher
        children: std.EnumArray(Direction, ?*Node) = .initFill(null),

        balance_factor: i8 = 0,

        /// Direction from parent
        fn dir(node: *Node) Direction {
            const parent = node.parent orelse return .right;
            return if (parent.children.get(.left) == node) Direction.left else Direction.right;
        }

        /// Check AVL validness for tests
        /// Returns depth of tree
        fn checkAVLValid(node: *Node) i64 {
            const depth_r = if (node.children.get(.right)) |n| n.checkAVLValid() else 0;
            const depth_l = if (node.children.get(.left))  |n| n.checkAVLValid() else 0;
            if (depth_r - depth_l != node.balance_factor) std.debug.panic("node {} bf {} != {}", .{node.val, node.balance_factor, depth_r-depth_l});
            if (node.children.get(.left)) |n| {
                debug.assert(n.val <= node.val);
                debug.assert(n.parent == node);
            }
            if (node.children.get(.right)) |n| {
                debug.assert(n.val >= node.val);
                debug.assert(n.parent == node);
            }
            return @max(depth_l, depth_r)+1;
        }

        fn setChild(node: *Node, direction: Direction, child: ?*Node) void {
            node.children.set(direction, child);
            if (child) |c| c.parent = node;
        }
    };

    pub fn init(gpa: std.mem.Allocator) Tree {
        return Tree{.gpa = gpa};
    }

    fn addToFreeList(tree: *Tree, node: *Node) void {
        if (tree.free_list_head) |head| {
            node.state.free.prev = tree.free_list_head;
            node.state.free.next = head.state.free.next;
            head.state.free.next = node;
        } else {
            tree.free_list_head = node;
        }
    }

    fn removeFromFreeList(tree: *Tree, node: *Node) void {
        if (node.state.free.next) |next| {
            next.state.free.prev = node.state.free.prev;
        }

        if (node.state.free.prev) |prev| {
            prev.state.free.next = node.state.free.next;
        } else {
            tree.root = node.state.free.next;
        }
    }

    /// Find value matching key
    pub fn find(tree: *Tree, key: K) ?*T {
        const node = tree.findNode(key) orelse return null;
        return &node.val;
    }

    pub fn findNode(tree: *Tree, key: K) ?*Node {
        var node = tree.root;

        while (node) |n| {
            switch (compare(key, n.val)) {
                .lt => node = n.children.get(.left),
                .gt => node = n.children.get(.right),
                .eq => return node,
            }
        }

        return null;
    }

    pub fn insert(tree: *Tree, val: T, key: K) !*Node {
        const new = try tree.gpa.create(Node);
        new.* = .{
            .parent = null,
            .val = val,
        };

        if (findInstertParent(tree, key)) |res| {
            const parent, const dir = res;
            new.parent = parent;
            parent.children.set(dir, new);
        } else {
            tree.root = new;
        }

        rebalanceAfterInsertion(tree, new);

        return new;
    }

    /// find parent for new node 
    fn findInstertParent(tree: *Tree, key: K) ?struct{*Node, Direction} {
        var node = tree.root orelse return null;

        while (true) {
            const dir = switch (compare(key, node.val)) {
                .lt, .eq => Direction.left,
                .gt => Direction.right,
            };
            node = node.children.get(dir) orelse return .{node, dir};
        }
    }

    fn rebalanceAfterInsertion(tree: *Tree, node: *Node) void {
        const parent = node.parent orelse return;
        const dir = node.dir();

        // Would result in +2/-2 balance factor
        if (parent.balance_factor == dir.balanceFactor()) {
            if (node.balance_factor == -dir.balanceFactor()) {
                _ = doubleRotate(tree, parent, dir.inverse());
            } else {
                _ = rotate(tree, parent, dir.inverse());
            }

            return;
        }

        parent.balance_factor += dir.balanceFactor();
        if (parent.balance_factor == 0) return;

        rebalanceAfterInsertion(tree, parent);
    }

    pub fn delete(tree: *Tree, val: *T) void {
        const node = valPtrToNode(val);
        const dir = node.dir();
        const parent_child_ptr  = if (node.parent) |p|
            p.children.getPtr(node.dir())
        else
            &tree.root;

        if (node.children.get(.left) == null) {
            parent_child_ptr.* = node.children.get(.right);
        } else if (node.children.get(.right) == null) {
            parent_child_ptr.* = node.children.get(.left);
        } else {
            const replacement = successor(node);

            // Successor has no left child
            const replacement_child = replacement.children.get(.right);
            const replacement_parent = replacement.parent.?;
            const replacement_dir = replacement.dir();
            replacement_parent.children.set(replacement_dir, replacement_child);
            
            parent_child_ptr.* = replacement;
            replacement.parent = node.parent;
            replacement.children = node.children;

            rebalanceAfterDeletion(tree, replacement_parent, replacement_dir);
            return;
        }

        if (node.parent) |parent| rebalanceAfterDeletion(tree, parent, dir);
        if (parent_child_ptr.*) |new_child| new_child.parent = node.parent;
    }

    /// Next node by address
    fn successor(start_node: *Node) *Node {
        var node = start_node.children.get(.right).?;

        while (true) {
            if (node.children.get(.left)) |n| {
                node = n;
            } else {
                return node;
            }
        }
    }

    fn rebalanceAfterDeletion(tree: *Tree, parent: *Node, dir: Direction) void {
        // Would result in +2/-2 balance factor
        if (parent.balance_factor == -dir.balanceFactor()) {
            const sibling = parent.children.get(dir.inverse()).?;
            const sibling_bf = sibling.balance_factor;
            const node = if (sibling_bf == dir.balanceFactor()) 
                doubleRotate(tree, parent, dir)
             else 
                rotate(tree, parent, dir);

            if (sibling_bf != 0 and node.parent != null) {
                rebalanceAfterDeletion(tree, node.parent.?, node.dir());
            }
            return;
        } 

        if (parent.balance_factor == 0) {
            parent.balance_factor = -dir.balanceFactor();
            return;
        }
        parent.balance_factor = 0;

        if (parent.parent) |g| rebalanceAfterDeletion(tree, g, parent.dir());
    }

    fn rotate(tree: *Tree, root: *Node, dir: Direction) *Node {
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
            tree.root = child;
        }

        if (child.balance_factor == 0) {
            root.balance_factor = -dir.balanceFactor();
            child.balance_factor = dir.balanceFactor();
        } else {
            root.balance_factor = 0;
            child.balance_factor = 0;
        }

        return child;
    }

    fn doubleRotate(tree: *Tree, root: *Node, dir: Direction) *Node {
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
            tree.root = child_inner;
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

        return child_inner;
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

    pub fn valPtrToNode(val: *T) *Node {
        return @alignCast(@fieldParentPtr("val", val));
    }

    pub fn debugPrint(node: *Node, depth: u32, dir: Direction) void {
        if (node.children.get(.right)) |r| debugPrint(r, depth+1, .left)
        else debug.log_writer.writeByte('\n') catch {};

        for (0..(depth)*4) |_| _ = debug.log_writer.writeByte(' ') catch {};
        _ = debug.log_writer.print(" {s}--{}:{}\n", .{if (dir == .right) "𜸽" else "𜸛", node.val, node.balance_factor}) catch {};

        if (node.children.get(.left)) |r| debugPrint(r, depth+1, .right)
        else debug.log_writer.writeByte('\n') catch {};

        _ = debug.log_writer.flush() catch {};
    }
};}
 
pub fn tests() !void {
    const f = struct {fn f(a: u8, b: u8) std.math.Order {return std.math.order(a, b);}}.f;
    var tree = AVLTree(u8, u8, f).init(kernel.gpa);

    var rand = std.Random.Xoroshiro128.init(5535385);

    for (0..0) |_| {
        const i: u8 = @truncate(rand.next());
        _ = try tree.insert(i, i);
        _ = tree.root.?.checkAVLValid();
    }

    for (0..128) |i| {
        _ = try tree.insert(@intCast(i), @intCast(i));
        _ = tree.root.?.checkAVLValid();
    }

    for (0..128) |inv| {
        const i = 255-@as(u8, @intCast(inv));
        _ = try tree.insert(i, i);
        _ = tree.root.?.checkAVLValid();
    }

    for (0..254) |i| {
        tree.delete(tree.find(@intCast(i)).?);
        debug.assert(tree.find(@intCast(i)) == null);
        _ = tree.root.?.checkAVLValid();
    }
}
