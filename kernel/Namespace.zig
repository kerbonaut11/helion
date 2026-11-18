//! Collection of objects with shared permissions

const std = @import("std");
const kernel = @import("kernel");
const gpa = kernel.gpa;
const Mutex = kernel.sync.Mutex;
const Object = kernel.Object;
const Namespace = @This();

pub const sep_ch = '.';
pub const end_ch = ':';

var map_lock = Mutex{};
var by_name: std.StringHashMapUnmanaged(*Namespace) = .empty;

lock: Mutex = .{},
path: []const u8,
objects: std.StringHashMapUnmanaged(*Object) = .empty,

pub fn init(path: []const u8) !*Namespace {
    const namespace = try gpa.create(Namespace);
    namespace.* = .{.path = path};
    try namespace.add();
    return namespace;
}

fn add(namespace: *Namespace) !void {
    map_lock.aquire();
    defer map_lock.release();

    const get_res = try by_name.getOrPut(gpa, namespace.path);
    if (get_res.found_existing) return error.AlreadyInUse;
    get_res.value_ptr.* = namespace;
}

pub fn addObject(namespace: *Namespace, object: *Object) !void {
    namespace.lock.aquire();
    defer namespace.lock.release();

    const get_res = try namespace.objects.getOrPut(gpa, object.path);
    if (get_res.found_existing) return error.AlreadyInUse;
    get_res.value_ptr.* = object;
}

pub fn getObject(namespace: *Namespace, path: []const u8) ?*Object {
    namespace.lock.aquire();
    defer namespace.lock.release();

    return namespace.objects.get(path);
}


pub fn byName(path: []const u8) ?*Namespace {
    map_lock.aquire();
    defer map_lock.release();

    return by_name.get(path);
}
