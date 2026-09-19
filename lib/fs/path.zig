const std = @import("helion");

const seperator = '/';

const Segment = union(enum) {
    /// parent dir ".."
    parent,
    /// nop "."
    self,
    name: []const u8,

    pub fn fromStr(str: []const u8) Segment {
        if (std.mem.eql(u8, str, ".") or str.len == 0) return .self;
        if (std.mem.eql(u8, str, "..")) return .parent;
        return .{.name = str};
    }
};

/// Returns first segment and remaining path
pub fn splitFirstSegment(path: []const u8) struct{Segment, []const u8} {
    var split = std.mem.splitScalar(u8, path, seperator);
    return .{
        Segment.fromStr(split.next() orelse ""),
        split.next() orelse "",
    };
}
