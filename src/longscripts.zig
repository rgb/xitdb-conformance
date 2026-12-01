//! longscripts <folder>
//!
//! Writes the scripts in tests/valid that are too long to write by hand. They are
//! written to be read like the others, and all the numbers in them, expectations
//! included, are arithmetic here and don't come from the engine. So unlike gen's
//! scripts, what they expect is a claim that `run` can find wrong. They're committed,
//! and the gate checks that this still writes exactly them.
//!
//! The `deep-*` scripts are about the difference between rewriting in place and
//! copying. A transaction changes in place what it made itself, and copies what's
//! older than its start or a freeze. If a script only touches a few keys per
//! transaction, or has one transaction per write, then an engine that gets this wrong
//! in either direction writes the same file. These have transactions of hundreds of
//! writes that go back through what they made, so it can't.
//!
//! The `iterator-tiers*` scripts walk collections that are several levels deep, from
//! starting points on either side of where a block or a node ends.
//!
//! The others are the same sort of thing for compaction and replication, which need a
//! lot of data, or a lot of ops per sync.

const std = @import("std");

const Io = std.Io;
const Allocator = std.mem.Allocator;

fn fail(comptime fmt: []const u8, args: anytype) noreturn {
    std.debug.print("longscripts: " ++ fmt ++ "\n", args);
    std.process.exit(1);
}

const S = struct {
    w: *Io.Writer,
    depth: usize = 0,
    has_ops: [4]bool = @splat(false),

    fn separator(self: *S) !void {
        if (self.has_ops[self.depth]) try self.w.writeAll(",");
        self.has_ops[self.depth] = true;
        try self.w.writeAll("\n");
        for (0..(self.depth + 2) * 2) |_| try self.w.writeAll(" ");
    }

    fn op(self: *S, comptime fmt: []const u8, args: anytype) !void {
        try self.separator();
        try self.w.print(fmt, args);
    }

    /// an op whose text ends with the start of a list of ops
    fn open(self: *S, comptime fmt: []const u8, args: anytype) !void {
        try self.op(fmt, args);
        self.depth += 1;
        self.has_ops[self.depth] = false;
    }

    fn close(self: *S, text: []const u8) !void {
        self.depth -= 1;
        try self.w.writeAll("\n");
        for (0..(self.depth + 2) * 2) |_| try self.w.writeAll(" ");
        try self.w.writeAll(text);
    }

    // a new moment, starting from the last one, as the README's examples do

    fn beginMoment(self: *S) !void {
        try self.op("{{\"op\":\"read_path_slot\",\"on\":\"root\",\"path\":[{{\"array_list_get\":-1}}],\"as\":\"last\"}}", .{});
        try self.open("{{\"op\":\"write_path\",\"on\":\"root\",\"path\":[\"array_list_init\",\"array_list_append\",{{\"write\":{{\"slot\":{{\"var\":\"last\"}}}}}},{{\"hash_map_init\":{{}}}},{{\"ctx\":{{\"as\":\"m\",\"ops\":[", .{});
    }

    fn endMoment(self: *S) !void {
        try self.close("]}}]}");
    }

    // everything from before this has to be copied now, and the map as well
    fn freeze(self: *S) !void {
        try self.op("{{\"op\":\"db_freeze\",\"note\":\"from here on, what this transaction has made so far gets copied too\"}}", .{});
        try self.op("{{\"op\":\"write_path\",\"on\":\"m\",\"path\":[{{\"hash_map_init\":{{}}}}],\"as\":\"m\"}}", .{});
    }

    fn write(self: *S, comptime fmt: []const u8, args: anytype) !void {
        try self.op("{{\"op\":\"write_path\",\"on\":\"m\",\"path\":[" ++ fmt ++ "]}}", args);
    }

    fn readMoment(self: *S, index: i64) !void {
        try self.op("{{\"op\":\"read_path\",\"on\":\"root\",\"path\":[{{\"array_list_get\":{d}}}],\"as\":\"moment\"}}", .{index});
    }
};

/// a clone of what's under `key`, made with a freeze on its cursor, so that writes through
/// it copy what's older than that point, even if this transaction made it. it's for the end
/// of a transaction: writing to the original after this would be two headers for one tree.
fn cloneFrozen(s: *S, comptime key: []const u8, comptime clone_key: []const u8) !void {
    try s.op("{{\"op\":\"read_path_slot\",\"on\":\"m\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"" ++ key ++ "\"}}}}}}],\"as\":\"original\"}}", .{});
    try s.op("{{\"op\":\"write_path\",\"on\":\"m\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"" ++ clone_key ++ "\"}}}}}}],\"as\":\"clone\"}}", .{});
    try s.op("{{\"op\":\"write\",\"on\":\"clone\",\"data\":{{\"slot\":{{\"var\":\"original\"}}}}}}", .{});
    try s.op("{{\"op\":\"freeze\",\"on\":\"clone\"}}", .{});
}

fn begin(w: *Io.Writer, description: []const u8) !S {
    try w.print("{{\n  \"format\": \"xitdb-script/1\",\n  \"description\": \"{s} Written by src/longscripts.zig.\",\n  \"hash_size\": 20,\n  \"hash_id\": \"sha1\",\n  \"file_id\": \"0011223344556677\",\n  \"ops\": [", .{description});
    return .{ .w = w };
}

fn end(w: *Io.Writer) !void {
    try w.writeAll("\n  ]\n}\n");
}

// the deep transactions, with array lists and hash maps

// these go in format strings, which is why the braces are doubled
const GET_LIST = "{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"list\"}}}}}},\"array_list_init\"";

fn putKey(s: *S, i: u64, value: u64) !void {
    if (value % 10 == 3) {
        try s.write("{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"key-{d}\"}}}}}},{{\"write\":{{\"bytes\":\"the value {d}, which is too long for a slot\"}}}}", .{ i, value });
    } else {
        try s.write("{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"key-{d}\"}}}}}},{{\"write\":{{\"uint\":{d}}}}}", .{ i, value });
    }
}

fn removeKey(s: *S, i: u64) !void {
    try s.write("{{\"hash_map_remove\":{{\"sha1\":\"key-{d}\"}}}}", .{i});
}

fn listAppend(s: *S, value: u64) !void {
    try s.write(GET_LIST ++ ",\"array_list_append\",{{\"write\":{{\"uint\":{d}}}}}", .{value});
}

fn listSet(s: *S, index: u64, value: u64) !void {
    try s.write(GET_LIST ++ ",{{\"array_list_get\":{d}}},{{\"write\":{{\"uint\":{d}}}}}", .{ index, value });
}

fn listSlice(s: *S, size: u64) !void {
    try s.write(GET_LIST ++ ",{{\"array_list_slice\":{{\"size\":{d}}}}}", .{size});
}

/// `hash` nibbles from the low end are 0 and the next is 1, so the keys
/// share ever more of the path into the trie, which goes as deep as they do
fn deepHash(level: u64) [40]u8 {
    var hex: [40]u8 = @splat('0');
    hex[39 - @as(usize, @intCast(level))] = '1';
    return hex;
}

fn putDeep(s: *S, level: u64, value: u64) !void {
    const hex = deepHash(level);
    try s.write("{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"deep\"}}}}}},{{\"hash_map_init\":{{}}}},{{\"hash_map_get\":{{\"value\":{{\"hex\":\"{s}\"}}}}}},{{\"write\":{{\"uint\":{d}}}}}", .{ &hex, value });
}

fn putCounted(s: *S, i: u64, value: u64) !void {
    try s.write("{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"counted\"}}}}}},{{\"hash_map_init\":{{\"counted\":true}}}},{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"c{d}\"}}}}}},{{\"write\":{{\"uint\":{d}}}}}", .{ i, value });
}

fn removeCounted(s: *S, i: u64) !void {
    try s.write("{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"counted\"}}}}}},{{\"hash_map_init\":{{\"counted\":true}}}},{{\"hash_map_remove\":{{\"sha1\":\"c{d}\"}}}}", .{i});
}

fn putSet(s: *S, comptime name: []const u8, comptime init: []const u8, i: u64) !void {
    try s.write("{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"" ++ name ++ "\"}}}}}},{{\"hash_map_init\":" ++ init ++ "}},{{\"hash_map_get\":{{\"key\":{{\"sha1\":\"s{d}\"}}}}}},{{\"write\":{{\"bytes\":\"s{d}\"}}}}", .{ i, i });
}

fn removeSet(s: *S, comptime name: []const u8, comptime init: []const u8, i: u64) !void {
    try s.write("{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"" ++ name ++ "\"}}}}}},{{\"hash_map_init\":" ++ init ++ "}},{{\"hash_map_remove\":{{\"sha1\":\"s{d}\"}}}}", .{i});
}

const SET = "{{\"set\":true}}";
const COUNTED_SET = "{{\"counted\":true,\"set\":true}}";

fn deepTries(w: *Io.Writer) !void {
    var s = try begin(w, "Hash maps of every kind and an array list, in transactions of hundreds of writes that go back through the blocks they made, which are rewritten in place, and through older ones, which are copied. It has a freeze halfway through one, after which what that transaction made gets copied too.");

    try s.beginMoment();
    for (0..300) |i| try putKey(&s, i, i);
    for (0..300) |i| try listAppend(&s, i);
    for (0..14) |level| try putDeep(&s, level, level);
    for (0..100) |i| try putCounted(&s, i, i);
    for (0..100) |i| try putSet(&s, "set", SET, i);
    for (0..100) |i| try putSet(&s, "counted_set", COUNTED_SET, i);
    // back through what this transaction made
    for (0..50) |i| try putKey(&s, i * 3, 1000 + i);
    for (0..30) |i| try removeKey(&s, 100 + i);
    for (0..10) |i| try putKey(&s, 100 + i, 2000 + i);
    for (0..50) |i| try listSet(&s, (i * 7) % 300, 3000 + i);
    try listSlice(&s, 200);
    for (0..20) |i| try listAppend(&s, 4000 + i);
    for (0..14) |level| try putDeep(&s, level, 100 + level);
    for (0..20) |i| try removeCounted(&s, i);
    for (0..20) |i| try removeSet(&s, "counted_set", COUNTED_SET, i);
    try s.endMoment();

    try s.beginMoment();
    // what the last transaction made is old now, and only the first touch copies it
    for (0..150) |i| try putKey(&s, i * 2, 5000 + i);
    for (300..450) |i| try putKey(&s, i, i);
    for (0..200) |i| try listAppend(&s, 6000 + i);
    for (0..50) |i| try listSet(&s, (i * 11) % 420, 7000 + i);
    for (0..14) |level| try putDeep(&s, level, 200 + level);
    for (0..40) |i| try putCounted(&s, 100 + i, i);
    for (0..40) |i| try removeCounted(&s, 20 + i);
    for (0..40) |i| try putSet(&s, "set", SET, 100 + i);
    for (0..40) |i| try removeSet(&s, "set", SET, i);
    // and this goes through what those copies are now
    for (0..50) |i| try putKey(&s, i * 2, 8000 + i);
    try s.endMoment();

    try s.beginMoment();
    for (0..100) |i| try putKey(&s, i * 4, 9000 + i);
    for (0..50) |i| try listAppend(&s, 10000 + i);
    try s.freeze();
    for (0..100) |i| try putKey(&s, i * 4, 11000 + i);
    for (0..50) |i| try listSet(&s, 420 + i, 12000 + i);
    for (0..14) |level| try putDeep(&s, level, 300 + level);
    try listSlice(&s, 100);
    for (0..30) |i| try listAppend(&s, 13000 + i);
    // through frozen cursors, which copy what this transaction made before them
    try cloneFrozen(&s, "list", "list_clone");
    for (0..100) |i| try s.op("{{\"op\":\"write_path\",\"on\":\"clone\",\"path\":[\"array_list_init\",\"array_list_append\",{{\"write\":{{\"uint\":{d}}}}}]}}", .{14000 + i});
    for (0..50) |i| try s.op("{{\"op\":\"write_path\",\"on\":\"clone\",\"path\":[\"array_list_init\",{{\"array_list_get\":{d}}},{{\"write\":{{\"uint\":{d}}}}}]}}", .{ i * 2, 15000 + i });
    try cloneFrozen(&s, "counted", "counted_clone");
    for (0..60) |i| try s.op("{{\"op\":\"write_path\",\"on\":\"clone\",\"path\":[{{\"hash_map_init\":{{\"counted\":true}}}},{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"clone-{d}\"}}}}}},{{\"write\":{{\"uint\":{d}}}}}]}}", .{ i, i });
    try s.endMoment();

    // what came of it. the sizes are 300 - 100 + 20, then 200 more, then 50 more, cut to 100, then 30 more
    for ([_]u64{ 220, 420, 130 }, 0..) |size, moment| {
        try s.readMoment(@intCast(moment));
        try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"list\"}}}}}}],\"as\":\"list\"}}", .{});
        try s.op("{{\"op\":\"count\",\"on\":\"list\",\"expect\":{d}}}", .{size});
    }
    try s.readMoment(0);
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"key-1\"}}}}}}],\"as\":\"v\"}}", .{});
    try s.op("{{\"op\":\"read_uint\",\"on\":\"v\",\"expect\":1}}", .{});
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"key-120\"}}}}}}],\"expect_null\":true,\"note\":\"removed, and not one of the ten put back\"}}", .{});
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"counted\"}}}}}}],\"as\":\"counted\"}}", .{});
    try s.op("{{\"op\":\"count\",\"on\":\"counted\",\"expect\":80}}", .{});
    try s.readMoment(1);
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"key-2\"}}}}}}],\"as\":\"v\"}}", .{});
    try s.op("{{\"op\":\"read_uint\",\"on\":\"v\",\"expect\":8001,\"note\":\"written twice in this moment\"}}", .{});
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"counted\"}}}}}}],\"as\":\"counted\"}}", .{});
    try s.op("{{\"op\":\"count\",\"on\":\"counted\",\"expect\":80}}", .{});
    try s.readMoment(2);
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"key-4\"}}}}}}],\"as\":\"v\"}}", .{});
    try s.op("{{\"op\":\"read_uint\",\"on\":\"v\",\"expect\":11001,\"note\":\"written on either side of the freeze\"}}", .{});
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"list\"}}}}}},{{\"array_list_get\":-1}}],\"as\":\"v\"}}", .{});
    try s.op("{{\"op\":\"read_uint\",\"on\":\"v\",\"expect\":13029}}", .{});
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"list_clone\"}}}}}}],\"as\":\"clone\"}}", .{});
    try s.op("{{\"op\":\"count\",\"on\":\"clone\",\"expect\":230}}", .{});
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"list\"}}}}}},{{\"array_list_get\":0}}],\"as\":\"v\",\"note\":\"the clone's writes didn't reach the original\"}}", .{});
    try s.op("{{\"op\":\"read_uint\",\"on\":\"v\",\"expect\":7000}}", .{});
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"list_clone\"}}}}}},{{\"array_list_get\":0}}],\"as\":\"v\"}}", .{});
    try s.op("{{\"op\":\"read_uint\",\"on\":\"v\",\"expect\":15000}}", .{});
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"counted_clone\"}}}}}}],\"as\":\"clone\"}}", .{});
    try s.op("{{\"op\":\"count\",\"on\":\"clone\",\"expect\":140}}", .{});
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"counted\"}}}}}}],\"as\":\"counted\"}}", .{});
    try s.op("{{\"op\":\"count\",\"on\":\"counted\",\"expect\":80}}", .{});
    try end(w);
}

// the deep transactions, with linked array lists

const GET_LINKED = "{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"list\"}}}}}},\"linked_array_list_init\"";

/// follows what a list's size will be, so that every index in the script is in range
const Linked = struct {
    s: *S,
    size: u64,

    fn append(self: *Linked, value: u64) !void {
        try self.s.write(GET_LINKED ++ ",\"linked_array_list_append\",{{\"write\":{{\"uint\":{d}}}}}", .{value});
        self.size += 1;
    }

    fn insert(self: *Linked, i: u64, value: u64) !void {
        try self.s.write(GET_LINKED ++ ",{{\"linked_array_list_insert\":{d}}},{{\"write\":{{\"uint\":{d}}}}}", .{ (i * 37) % self.size, value });
        self.size += 1;
    }

    fn remove(self: *Linked, i: u64) !void {
        try self.s.write(GET_LINKED ++ ",{{\"linked_array_list_remove\":{d}}}", .{(i * 53) % self.size});
        self.size -= 1;
    }

    fn set(self: *Linked, i: u64, value: u64) !void {
        try self.s.write(GET_LINKED ++ ",{{\"linked_array_list_get\":{d}}},{{\"write\":{{\"uint\":{d}}}}}", .{ (i * 11) % self.size, value });
    }

    fn slice(self: *Linked, offset: u64, size: u64) !void {
        try self.s.write(GET_LINKED ++ ",{{\"linked_array_list_slice\":{{\"offset\":{d},\"size\":{d}}}}}", .{ offset, size });
        self.size = size;
    }
};

fn deepLinked(w: *Io.Writer) !void {
    var s = try begin(w, "A linked array list, in transactions of hundreds of writes whose tree nodes are rewritten in place if the transaction made them and copied if not, with a freeze halfway through one and a concat at the end of it.");
    var list: Linked = .{ .s = &s, .size = 0 };

    try s.beginMoment();
    for (0..300) |i| try list.append(i);
    for (0..60) |i| try list.insert(i, 1000 + i);
    for (0..60) |i| try list.remove(i);
    for (0..40) |i| try list.set(i, 2000 + i);
    try list.slice(20, 200);
    for (0..40) |i| try list.append(3000 + i);
    try s.endMoment();
    const first_size = list.size;

    try s.beginMoment();
    for (0..100) |i| try list.append(4000 + i);
    for (0..40) |i| try list.insert(i + 60, 5000 + i);
    for (0..40) |i| try list.remove(i + 60);
    for (0..30) |i| try list.set(i + 40, 6000 + i);
    try s.endMoment();
    const second_size = list.size;

    try s.beginMoment();
    for (0..60) |i| try list.append(7000 + i);
    try s.freeze();
    for (0..60) |i| try list.insert(i + 100, 8000 + i);
    for (0..30) |i| try list.remove(i + 100);
    for (0..30) |i| try list.set(i + 70, 9000 + i);
    for (0..40) |i| try s.write("{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"other\"}}}}}},\"linked_array_list_init\",\"linked_array_list_append\",{{\"write\":{{\"uint\":{d}}}}}", .{10000 + i});
    try s.op("{{\"op\":\"read_path_slot\",\"on\":\"m\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"other\"}}}}}}],\"as\":\"other\"}}", .{});
    try s.write(GET_LINKED ++ ",{{\"linked_array_list_concat\":{{\"list\":{{\"var\":\"other\"}}}}}}", .{});
    list.size += 40;
    try s.endMoment();
    const third_size = list.size;

    try s.beginMoment();
    for (0..50) |i| try list.append(11000 + i);
    for (0..20) |i| try list.remove(i + 130);
    // through a frozen cursor, which copies the nodes this transaction made before it
    try cloneFrozen(&s, "list", "list_clone");
    var clone_size = list.size;
    for (0..60) |i| {
        try s.op("{{\"op\":\"write_path\",\"on\":\"clone\",\"path\":[\"linked_array_list_init\",\"linked_array_list_append\",{{\"write\":{{\"uint\":{d}}}}}]}}", .{12000 + i});
        clone_size += 1;
    }
    for (0..20) |i| {
        try s.op("{{\"op\":\"write_path\",\"on\":\"clone\",\"path\":[\"linked_array_list_init\",{{\"linked_array_list_insert\":{d}}},{{\"write\":{{\"uint\":{d}}}}}]}}", .{ (i * 37) % clone_size, 13000 + i });
        clone_size += 1;
    }
    for (0..20) |i| {
        try s.op("{{\"op\":\"write_path\",\"on\":\"clone\",\"path\":[\"linked_array_list_init\",{{\"linked_array_list_remove\":{d}}}]}}", .{(i * 53) % clone_size});
        clone_size -= 1;
    }
    try s.endMoment();

    for ([_]u64{ first_size, second_size, third_size, list.size }, 0..) |size, moment| {
        try s.readMoment(@intCast(moment));
        try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"list\"}}}}}}],\"as\":\"list\"}}", .{});
        try s.op("{{\"op\":\"count\",\"on\":\"list\",\"expect\":{d}}}", .{size});
    }
    try s.op("{{\"op\":\"read_path\",\"on\":\"list\",\"path\":[{{\"linked_array_list_get\":-1}}],\"as\":\"v\"}}", .{});
    try s.op("{{\"op\":\"read_uint\",\"on\":\"v\",\"expect\":11049}}", .{});
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"list_clone\"}}}}}}],\"as\":\"clone\"}}", .{});
    try s.op("{{\"op\":\"count\",\"on\":\"clone\",\"expect\":{d}}}", .{clone_size});
    try end(w);
}

// the deep transactions, with sorted maps and sets

/// 7919 and 1000 share no factor, so these are all different, and in no order. every
/// fifth one is too long to be in a slot.
fn writeSortedKey(buffer: []u8, i: u64) []const u8 {
    const base = (i * 7919) % 1000;
    return (if (base % 5 == 0)
        std.fmt.bufPrint(buffer, "a sorted key that is too long for a slot {d:0>4}", .{base})
    else
        std.fmt.bufPrint(buffer, "s{d:0>4}", .{base})) catch unreachable;
}

const GET_SORTED = "{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"sorted\"}}}}}},{{\"sorted_map_init\":{{}}}}";
const GET_SORTED_SET = "{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"set\"}}}}}},{{\"sorted_map_init\":{{\"set\":true}}}}";

fn sortedPut(s: *S, i: u64, value: u64) !void {
    var buffer: [64]u8 = undefined;
    try s.write(GET_SORTED ++ ",{{\"sorted_map_get\":{{\"value\":\"{s}\"}}}},{{\"write\":{{\"uint\":{d}}}}}", .{ writeSortedKey(&buffer, i), value });
}

fn sortedRemove(s: *S, i: u64) !void {
    var buffer: [64]u8 = undefined;
    try s.write(GET_SORTED ++ ",{{\"sorted_map_remove\":\"{s}\"}}", .{writeSortedKey(&buffer, i)});
}

fn setPut(s: *S, i: u64) !void {
    var buffer: [64]u8 = undefined;
    try s.write(GET_SORTED_SET ++ ",{{\"sorted_map_get\":{{\"key\":\"{s}\"}}}}", .{writeSortedKey(&buffer, i)});
}

fn setRemove(s: *S, i: u64) !void {
    var buffer: [64]u8 = undefined;
    try s.write(GET_SORTED_SET ++ ",{{\"sorted_map_remove\":\"{s}\"}}", .{writeSortedKey(&buffer, i)});
}

fn deepSorted(w: *Io.Writer) !void {
    var s = try begin(w, "A sorted map and a sorted set, in transactions of hundreds of writes whose tree nodes are rewritten in place if the transaction made them and copied if not, with a freeze halfway through one.");

    try s.beginMoment();
    for (0..300) |i| try sortedPut(&s, i, i);
    for (0..50) |i| try sortedPut(&s, i * 2, 1000 + i);
    for (100..160) |i| try sortedRemove(&s, i);
    for (100..120) |i| try sortedPut(&s, i, 2000 + i);
    for (0..150) |i| try setPut(&s, i);
    for (50..90) |i| try setRemove(&s, i);
    try s.endMoment();

    try s.beginMoment();
    for (300..400) |i| try sortedPut(&s, i, i);
    for (0..50) |i| try sortedPut(&s, i * 2, 3000 + i);
    for (200..240) |i| try sortedRemove(&s, i);
    for (150..200) |i| try setPut(&s, i);
    try s.endMoment();

    try s.beginMoment();
    for (400..460) |i| try sortedPut(&s, i, i);
    try s.freeze();
    for (400..430) |i| try sortedPut(&s, i, 4000 + i);
    for (240..260) |i| try sortedRemove(&s, i);
    for (90..100) |i| try setRemove(&s, i);
    // through a frozen cursor, which copies the nodes this transaction made before it
    try cloneFrozen(&s, "sorted", "sorted_clone");
    var buffer: [64]u8 = undefined;
    for (460..520) |i| try s.op("{{\"op\":\"write_path\",\"on\":\"clone\",\"path\":[{{\"sorted_map_init\":{{}}}},{{\"sorted_map_get\":{{\"value\":\"{s}\"}}}},{{\"write\":{{\"uint\":{d}}}}}]}}", .{ writeSortedKey(&buffer, i), i });
    for (260..280) |i| try s.op("{{\"op\":\"write_path\",\"on\":\"clone\",\"path\":[{{\"sorted_map_init\":{{}}}},{{\"sorted_map_remove\":\"{s}\"}}]}}", .{writeSortedKey(&buffer, i)});
    try s.endMoment();

    // 300 - 60 + 20, then 100 - 40 more, then 60 - 20 more, and 150 - 40, then 50 more, then 10 fewer
    for ([_][2]u64{ .{ 260, 110 }, .{ 320, 160 }, .{ 360, 150 } }, 0..) |counts, moment| {
        try s.readMoment(@intCast(moment));
        try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"sorted\"}}}}}}],\"as\":\"sorted\"}}", .{});
        try s.op("{{\"op\":\"count\",\"on\":\"sorted\",\"expect\":{d}}}", .{counts[0]});
        try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"set\"}}}}}}],\"as\":\"set\"}}", .{});
        try s.op("{{\"op\":\"count\",\"on\":\"set\",\"expect\":{d}}}", .{counts[1]});
    }
    try s.op("{{\"op\":\"read_path\",\"on\":\"sorted\",\"path\":[{{\"sorted_map_get\":{{\"value\":\"{s}\"}}}}],\"as\":\"v\"}}", .{writeSortedKey(&buffer, 401)});
    try s.op("{{\"op\":\"read_uint\",\"on\":\"v\",\"expect\":4401,\"note\":\"written on either side of the freeze\"}}", .{});
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"sorted_clone\"}}}}}}],\"as\":\"clone\"}}", .{});
    try s.op("{{\"op\":\"count\",\"on\":\"clone\",\"expect\":400,\"note\":\"60 more than the map it's a clone of, and 20 fewer\"}}", .{});
    try end(w);
}

/// `{"key": ...}` on a map, where it copies what it goes through though it only touches the key
fn sortedTouch(s: *S, i: u64) !void {
    var buffer: [64]u8 = undefined;
    try s.write(GET_SORTED ++ ",{{\"sorted_map_get\":{{\"key\":\"{s}\"}}}}", .{writeSortedKey(&buffer, i)});
}

fn deepSortedExisting(w: *Io.Writer) !void {
    var s = try begin(w, "A sorted set three levels deep, in later transactions that put keys it already has. That writes nothing below its header, so the branches over an unchanged leaf aren't copied. Around them are keys that do change the tree, a freeze, and a frozen cursor, and in a sorted map the same thing copies the leaf and the branches.");

    // a leaf holds 16 keys and a branch 16 children, so this many need a third level
    try s.beginMoment();
    for (0..300) |i| try setPut(&s, i);
    for (0..300) |i| try sortedPut(&s, i, i);
    try s.endMoment();

    // every key, and all this moment adds to the set is a copy of its header
    try s.beginMoment();
    for (0..300) |i| try setPut(&s, i);
    try s.endMoment();

    try s.beginMoment();
    for (0..100) |i| try sortedTouch(&s, i * 3);
    try s.endMoment();

    // new keys copy their way down, and the existing keys around them, under this
    // transaction's nodes or older ones, don't change that
    try s.beginMoment();
    for (0..40) |i| {
        try setPut(&s, i);
        try setPut(&s, 300 + i);
        try setPut(&s, 300 + i);
    }
    for (0..300) |i| try setPut(&s, i);
    try s.endMoment();

    try s.beginMoment();
    for (100..120) |i| try setRemove(&s, i);
    for (100..110) |i| try setPut(&s, i);
    for (0..100) |i| try setPut(&s, i);
    try s.endMoment();

    // after a freeze, what this transaction made is old too, and there's still nothing to copy
    try s.beginMoment();
    for (340..360) |i| try setPut(&s, i);
    try s.freeze();
    for (340..360) |i| try setPut(&s, i);
    for (0..100) |i| try setPut(&s, i);
    try cloneFrozen(&s, "set", "set_clone");
    var buffer: [64]u8 = undefined;
    for (340..360) |i| try s.op("{{\"op\":\"write_path\",\"on\":\"clone\",\"path\":[{{\"sorted_map_init\":{{\"set\":true}}}},{{\"sorted_map_get\":{{\"key\":\"{s}\"}}}}]}}", .{writeSortedKey(&buffer, i)});
    for (360..380) |i| try s.op("{{\"op\":\"write_path\",\"on\":\"clone\",\"path\":[{{\"sorted_map_init\":{{\"set\":true}}}},{{\"sorted_map_get\":{{\"key\":\"{s}\"}}}}]}}", .{writeSortedKey(&buffer, i)});
    for (0..100) |i| try s.op("{{\"op\":\"write_path\",\"on\":\"clone\",\"path\":[{{\"sorted_map_init\":{{\"set\":true}}}},{{\"sorted_map_get\":{{\"key\":\"{s}\"}}}}]}}", .{writeSortedKey(&buffer, i)});
    try s.endMoment();

    // 40 more, then 20 gone and 10 back, then 20 more
    for ([_]u64{ 300, 300, 300, 340, 330, 350 }, 0..) |count, moment| {
        try s.readMoment(@intCast(moment));
        try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"set\"}}}}}}],\"as\":\"set\"}}", .{});
        try s.op("{{\"op\":\"count\",\"on\":\"set\",\"expect\":{d}}}", .{count});
        try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"sorted\"}}}}}}],\"as\":\"sorted\"}}", .{});
        try s.op("{{\"op\":\"count\",\"on\":\"sorted\",\"expect\":300}}", .{});
    }
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"set_clone\"}}}}}}],\"as\":\"clone\"}}", .{});
    try s.op("{{\"op\":\"count\",\"on\":\"clone\",\"expect\":370}}", .{});
    try s.op("{{\"op\":\"read_path\",\"on\":\"clone\",\"path\":[{{\"sorted_map_get\":{{\"key\":\"{s}\"}}}}],\"as\":\"k\"}}", .{writeSortedKey(&buffer, 379)});
    try s.op("{{\"op\":\"read_bytes\",\"on\":\"k\",\"expect\":\"{s}\"}}", .{writeSortedKey(&buffer, 379)});
    try s.op("{{\"op\":\"read_path\",\"on\":\"set\",\"path\":[{{\"sorted_map_get\":{{\"key\":\"{s}\"}}}}],\"expect_null\":true,\"note\":\"only the clone has this\"}}", .{writeSortedKey(&buffer, 379)});
    try s.op("{{\"op\":\"read_path\",\"on\":\"set\",\"path\":[{{\"sorted_map_get\":{{\"key\":\"{s}\"}}}}],\"expect_null\":true,\"note\":\"removed, and not one of the ten put back\"}}", .{writeSortedKey(&buffer, 115)});
    try s.op("{{\"op\":\"read_path\",\"on\":\"set\",\"path\":[{{\"sorted_map_get\":{{\"key\":\"{s}\"}}}}],\"as\":\"k\"}}", .{writeSortedKey(&buffer, 105)});
    try s.op("{{\"op\":\"read_bytes\",\"on\":\"k\",\"expect\":\"{s}\"}}", .{writeSortedKey(&buffer, 105)});
    try s.readMoment(2);
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"set\"}}}}}},{{\"sorted_map_get\":{{\"key\":\"{s}\"}}}}],\"expect_null\":true,\"note\":\"not until the next moment\"}}", .{writeSortedKey(&buffer, 300)});
    try end(w);
}

// iterators on collections that are several levels deep

const COUNT = 300;
const WALK = 20;
const STARTS = [_]i64{ 0, 1, 15, 16, 17, 100, 240, 255, 256, 257, 298, 299, -1, -2, -16, -17, -100, -256, -257, -300 };
const OUT_OF_RANGE = [_]i64{ 300, 301, 1300, -301, -1300 };

fn resolve(start: i64) u64 {
    return @intCast(if (start < 0) start + COUNT else start);
}

fn walkUints(s: *S, from: u64, steps: u64) !void {
    var value = from;
    for (0..steps) |_| {
        if (value == COUNT) break;
        try s.op("{{\"op\":\"next\",\"on\":\"it\",\"as\":\"e\",\"expect_null\":false}}", .{});
        try s.op("{{\"op\":\"read_uint\",\"on\":\"e\",\"expect\":{d}}}", .{value});
        value += 1;
    }
    if (value == COUNT) try s.op("{{\"op\":\"next\",\"on\":\"it\",\"expect_null\":true}}", .{});
}

/// an element appended and never written is a none slot marked full, as if it had been set to
/// nothing, and an iterator gives it. a linked array list has always done this, and an array
/// list does since 89da8e7, where before it was empty and an iterator skipped it.
fn walkHoles(s: *S, from: u64) !void {
    for (from..40) |i| {
        if (i % 3 == 0) {
            try s.op("{{\"op\":\"next\",\"on\":\"it\",\"as\":\"e\",\"expect_null\":false}}", .{});
            try s.op("{{\"op\":\"slot\",\"on\":\"e\",\"expect\":{{\"tag\":\"none\",\"full\":true}}}}", .{});
        } else {
            try s.op("{{\"op\":\"next\",\"on\":\"it\",\"as\":\"e\",\"expect_null\":false}}", .{});
            try s.op("{{\"op\":\"read_uint\",\"on\":\"e\",\"expect\":{d}}}", .{i});
        }
    }
    try s.op("{{\"op\":\"next\",\"on\":\"it\",\"expect_null\":true}}", .{});
}

fn tiersOfList(s: *S, comptime list_init: []const u8, comptime list_append: []const u8) !void {
    try s.beginMoment();
    for (0..COUNT) |i| {
        try s.write("{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"list\"}}}}}}," ++ list_init ++ "," ++ list_append ++ ",{{\"write\":{{\"uint\":{d}}}}}", .{i});
    }
    // appended and never written, and running over the end of a block
    for (0..40) |i| {
        if (i % 3 == 0) {
            try s.write("{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"holes\"}}}}}}," ++ list_init ++ "," ++ list_append, .{});
        } else {
            try s.write("{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"holes\"}}}}}}," ++ list_init ++ "," ++ list_append ++ ",{{\"write\":{{\"uint\":{d}}}}}", .{i});
        }
    }
    try s.endMoment();

    try s.readMoment(-1);
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"list\"}}}}}}],\"as\":\"list\"}}", .{});
    try s.op("{{\"op\":\"iterator\",\"on\":\"list\",\"as\":\"it\",\"note\":\"all of it\"}}", .{});
    try walkUints(s, 0, COUNT);
    for (STARTS) |start| {
        try s.op("{{\"op\":\"iterator\",\"on\":\"list\",\"from_index\":{d},\"as\":\"it\"}}", .{start});
        try walkUints(s, resolve(start), WALK);
    }
    for (OUT_OF_RANGE) |start| {
        try s.op("{{\"op\":\"iterator\",\"on\":\"list\",\"from_index\":{d},\"as\":\"it\"}}", .{start});
        try s.op("{{\"op\":\"next\",\"on\":\"it\",\"expect_null\":true}}", .{});
    }

    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"holes\"}}}}}}],\"as\":\"holes\"}}", .{});
    try s.op("{{\"op\":\"count\",\"on\":\"holes\",\"expect\":40}}", .{});
    try s.op("{{\"op\":\"iterator\",\"on\":\"holes\",\"as\":\"it\"}}", .{});
    try walkHoles(s, 0);
    try s.op("{{\"op\":\"iterator\",\"on\":\"holes\",\"from_index\":15,\"as\":\"it\",\"note\":\"15 was never written\"}}", .{});
    try walkHoles(s, 15);
}

fn iteratorTiers(w: *Io.Writer) !void {
    var s = try begin(w, "Iterators on an array list three levels deep, from either side of where each block ends, counting from either end, and past either end, and on a hash map 14 levels deep.");
    try tiersOfList(&s, "\"array_list_init\"", "\"array_list_append\"");

    // and a trie 14 levels deep. a slot's lowest nibble comes first, so at each level the
    // key that has a 0 there, and goes on down, comes before the one that has a 1
    try s.beginMoment();
    for (0..14) |level| try putDeep(&s, level, level);
    try s.endMoment();
    try s.readMoment(-1);
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"deep\"}}}}}}],\"as\":\"deep\"}}", .{});
    try s.op("{{\"op\":\"iterator\",\"on\":\"deep\",\"as\":\"it\"}}", .{});
    var level: u64 = 14;
    while (level > 0) {
        level -= 1;
        const hex = deepHash(level);
        try s.op("{{\"op\":\"next\",\"on\":\"it\",\"as\":\"e\",\"expect_null\":false}}", .{});
        try s.op("{{\"op\":\"read_key_value_pair\",\"on\":\"e\",\"value_as\":\"v\",\"expect_hash\":{{\"hex\":\"{s}\"}}}}", .{&hex});
        try s.op("{{\"op\":\"read_uint\",\"on\":\"v\",\"expect\":{d}}}", .{level});
    }
    try s.op("{{\"op\":\"next\",\"on\":\"it\",\"expect_null\":true}}", .{});
    try end(w);
}

fn iteratorTiersLinked(w: *Io.Writer) !void {
    var s = try begin(w, "Iterators on a linked array list several levels deep, from either side of where a node might end, counting from either end, and past either end.");
    try tiersOfList(&s, "\"linked_array_list_init\"", "\"linked_array_list_append\"");
    try end(w);
}

fn walkSorted(s: *S, from: u64, steps: u64) !void {
    var value = from;
    for (0..steps) |_| {
        if (value == COUNT) break;
        try s.op("{{\"op\":\"next\",\"on\":\"it\",\"as\":\"e\",\"expect_null\":false}}", .{});
        try s.op("{{\"op\":\"read_key_value_pair\",\"on\":\"e\",\"key_as\":\"k\",\"value_as\":\"v\"}}", .{});
        try s.op("{{\"op\":\"read_bytes\",\"on\":\"k\",\"expect\":\"k{d:0>4}\"}}", .{value});
        try s.op("{{\"op\":\"read_uint\",\"on\":\"v\",\"expect\":{d}}}", .{value});
        value += 1;
    }
    if (value == COUNT) try s.op("{{\"op\":\"next\",\"on\":\"it\",\"expect_null\":true}}", .{});
}

fn iteratorTiersSorted(w: *Io.Writer) !void {
    var s = try begin(w, "Iterators and rank on a sorted map several levels deep: from an index, from a key that's there, and from a key between two others.");

    try s.beginMoment();
    // 7 and 300 share no factor, so this reaches every key, in no order
    for (0..COUNT) |i| {
        const key = (i * 7) % COUNT;
        try s.write("{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"sorted\"}}}}}},{{\"sorted_map_init\":{{}}}},{{\"sorted_map_get\":{{\"value\":\"k{d:0>4}\"}}}},{{\"write\":{{\"uint\":{d}}}}}", .{ key, key });
    }
    try s.endMoment();

    try s.readMoment(-1);
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"sorted\"}}}}}}],\"as\":\"sorted\"}}", .{});
    try s.op("{{\"op\":\"iterator\",\"on\":\"sorted\",\"as\":\"it\",\"note\":\"all of it\"}}", .{});
    try walkSorted(&s, 0, COUNT);
    for (STARTS) |start| {
        try s.op("{{\"op\":\"iterator\",\"on\":\"sorted\",\"from_index\":{d},\"as\":\"it\"}}", .{start});
        try walkSorted(&s, resolve(start), WALK);
    }
    for (OUT_OF_RANGE) |start| {
        try s.op("{{\"op\":\"iterator\",\"on\":\"sorted\",\"from_index\":{d},\"as\":\"it\"}}", .{start});
        try s.op("{{\"op\":\"next\",\"on\":\"it\",\"expect_null\":true}}", .{});
    }

    // from a key, and how many keys come before it
    for ([_]u64{ 0, 1, 15, 16, 17, 100, 255, 256, 299 }) |key| {
        try s.op("{{\"op\":\"iterator\",\"on\":\"sorted\",\"from_key\":\"k{d:0>4}\",\"as\":\"it\"}}", .{key});
        try walkSorted(&s, key, WALK);
        // a key just after this one sorts before the next one
        try s.op("{{\"op\":\"iterator\",\"on\":\"sorted\",\"from_key\":\"k{d:0>4}x\",\"as\":\"it\"}}", .{key});
        try walkSorted(&s, key + 1, WALK);
    }
    for (0..COUNT) |key| {
        if (key % 7 != 0) continue;
        try s.op("{{\"op\":\"rank\",\"on\":\"sorted\",\"key\":\"k{d:0>4}\",\"expect\":{d}}}", .{ key, key });
        try s.op("{{\"op\":\"rank\",\"on\":\"sorted\",\"key\":\"k{d:0>4}x\",\"expect\":{d}}}", .{ key, key + 1 });
    }
    try end(w);
}

// compaction of array lists, whose partial blocks are copied in their own way

const LIST_SIZES = [_]u64{ 0, 1, 15, 16, 17, 255, 256, 257, 300 };
const SLICE_SIZES = [_]u64{ 0, 1, 5, 15, 16, 17, 100, 255, 256, 257, 299 };

fn compactPartialBlocks(w: *Io.Writer) !void {
    var s = try begin(w, "Compacting array lists of sizes either side of where a block fills up, and lists sliced from them, which share their blocks in the source and don't in the target, where what's past a list's end is gone. Then the target goes on being written to.");

    try s.beginMoment();
    for (LIST_SIZES) |size| {
        if (size == 0) try s.write("{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"list-0\"}}}}}},\"array_list_init\"", .{});
        for (0..size) |i| {
            try s.write("{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"list-{d}\"}}}}}},\"array_list_init\",\"array_list_append\",{{\"write\":{{\"uint\":{d}}}}}", .{ size, i });
        }
    }
    // never written, and running over the end of a block
    for (0..40) |i| {
        if (i % 3 == 0) {
            try s.write("{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"holes\"}}}}}},\"array_list_init\",\"array_list_append\"", .{});
        } else {
            try s.write("{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"holes\"}}}}}},\"array_list_init\",\"array_list_append\",{{\"write\":{{\"uint\":{d}}}}}", .{i});
        }
    }
    try s.endMoment();

    // sliced in a later transaction, so that they share what's before it
    try s.beginMoment();
    for (SLICE_SIZES) |size| {
        try s.op("{{\"op\":\"read_path_slot\",\"on\":\"m\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"list-300\"}}}}}}],\"as\":\"original\"}}", .{});
        try s.write("{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"sliced-{d}\"}}}}}},{{\"write\":{{\"slot\":{{\"var\":\"original\"}}}}}}", .{size});
        try s.write("{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"sliced-{d}\"}}}}}},\"array_list_init\",{{\"array_list_slice\":{{\"size\":{d}}}}}", .{ size, size });
    }
    try s.op("{{\"op\":\"read_path_slot\",\"on\":\"m\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"holes\"}}}}}}],\"as\":\"original\"}}", .{});
    try s.write("{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"holes-sliced\"}}}}}},{{\"write\":{{\"slot\":{{\"var\":\"original\"}}}}}}", .{});
    try s.write("{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"holes-sliced\"}}}}}},\"array_list_init\",{{\"array_list_slice\":{{\"size\":20}}}}", .{});
    try s.endMoment();

    try s.op("{{\"op\":\"compact\",\"into\":\"target\",\"file_id\":\"00000000000000bb\",\"offset_map\":\"memory\"}}", .{});
    try s.op("{{\"op\":\"use\",\"name\":\"target\"}}", .{});
    try s.op("{{\"op\":\"count\",\"on\":\"root\",\"expect\":1,\"note\":\"only the last moment\"}}", .{});
    try s.readMoment(0);
    for (LIST_SIZES) |size| {
        try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"list-{d}\"}}}}}}],\"as\":\"list\"}}", .{size});
        try s.op("{{\"op\":\"count\",\"on\":\"list\",\"expect\":{d}}}", .{size});
        if (size > 0) {
            try s.op("{{\"op\":\"read_path\",\"on\":\"list\",\"path\":[{{\"array_list_get\":-1}}],\"as\":\"v\"}}", .{});
            try s.op("{{\"op\":\"read_uint\",\"on\":\"v\",\"expect\":{d}}}", .{size - 1});
        }
    }
    for (SLICE_SIZES) |size| {
        try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"sliced-{d}\"}}}}}}],\"as\":\"list\"}}", .{size});
        try s.op("{{\"op\":\"count\",\"on\":\"list\",\"expect\":{d}}}", .{size});
        try s.op("{{\"op\":\"read_path\",\"on\":\"list\",\"path\":[{{\"array_list_get\":{d}}}],\"expect_null\":true}}", .{size});
        if (size > 0) {
            try s.op("{{\"op\":\"iterator\",\"on\":\"list\",\"from_index\":-1,\"as\":\"it\"}}", .{});
            try s.op("{{\"op\":\"next\",\"on\":\"it\",\"as\":\"e\",\"expect_null\":false}}", .{});
            try s.op("{{\"op\":\"read_uint\",\"on\":\"e\",\"expect\":{d}}}", .{size - 1});
            try s.op("{{\"op\":\"next\",\"on\":\"it\",\"expect_null\":true}}", .{});
        }
    }

    // the slots past the end are gone, so an iterator stops at the end here. the elements that
    // were never written are none slots marked full, which it gives
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"holes-sliced\"}}}}}}],\"as\":\"list\"}}", .{});
    try s.op("{{\"op\":\"count\",\"on\":\"list\",\"expect\":20}}", .{});
    try s.op("{{\"op\":\"iterator\",\"on\":\"list\",\"as\":\"it\"}}", .{});
    for (0..20) |i| {
        if (i % 3 == 0) {
            try s.op("{{\"op\":\"next\",\"on\":\"it\",\"as\":\"e\",\"expect_null\":false}}", .{});
            try s.op("{{\"op\":\"slot\",\"on\":\"e\",\"expect\":{{\"tag\":\"none\",\"full\":true}}}}", .{});
            continue;
        }
        try s.op("{{\"op\":\"next\",\"on\":\"it\",\"as\":\"e\",\"expect_null\":false}}", .{});
        try s.op("{{\"op\":\"read_uint\",\"on\":\"e\",\"expect\":{d}}}", .{i});
    }
    try s.op("{{\"op\":\"next\",\"on\":\"it\",\"expect_null\":true}}", .{});

    // and it can be written to, in a list that had its blocks to itself
    try s.beginMoment();
    for (SLICE_SIZES) |size| {
        try s.write("{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"sliced-{d}\"}}}}}},\"array_list_init\",\"array_list_append\",{{\"write\":{{\"uint\":{d}}}}}", .{ size, 1000 + size });
    }
    try s.endMoment();
    try s.readMoment(-1);
    for (SLICE_SIZES) |size| {
        try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"sliced-{d}\"}}}}}},{{\"array_list_get\":{d}}}],\"as\":\"v\"}}", .{ size, size });
        try s.op("{{\"op\":\"read_uint\",\"on\":\"v\",\"expect\":{d}}}", .{1000 + size});
    }
    try end(w);
}

/// a full block is the one thing a list's compaction remembers having copied, so it needs
/// a list that shares one with another list to show
fn compactFullBlocks(w: *Io.Writer) !void {
    var s = try begin(w, "Compacting array lists that share full blocks. Each full block is copied once, and the target's lists go on sharing it, while a partial one is copied for each list that has it. The lists are sizes that end on and just past a block, at two levels.");

    try s.beginMoment();
    for ([_]u64{ 16, 32, 40, 256, 272 }) |size| {
        for (0..size) |i| {
            try s.write("{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"original-{d}\"}}}}}},\"array_list_init\",\"array_list_append\",{{\"write\":{{\"uint\":{d}}}}}", .{ size, i });
        }
    }
    try s.endMoment();

    // clones in a later transaction, so that what they share is what the first one made.
    // each gets a new element, which only copies the blocks on its way there
    try s.beginMoment();
    for ([_]u64{ 16, 32, 40, 256, 272 }) |size| {
        try s.op("{{\"op\":\"read_path_slot\",\"on\":\"m\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"original-{d}\"}}}}}}],\"as\":\"original\"}}", .{size});
        try s.write("{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"clone-{d}\"}}}}}},{{\"write\":{{\"slot\":{{\"var\":\"original\"}}}}}}", .{size});
        try s.write("{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"clone-{d}\"}}}}}},\"array_list_init\",\"array_list_append\",{{\"write\":{{\"uint\":{d}}}}}", .{ size, 1000 + size });
    }
    try s.endMoment();

    try s.op("{{\"op\":\"compact\",\"into\":\"target\",\"file_id\":\"00000000000000bb\",\"offset_map\":\"memory\"}}", .{});
    try s.op("{{\"op\":\"use\",\"name\":\"target\"}}", .{});
    try s.readMoment(0);
    for ([_]u64{ 16, 32, 40, 256, 272 }) |size| {
        try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"original-{d}\"}}}}}}],\"as\":\"list\"}}", .{size});
        try s.op("{{\"op\":\"count\",\"on\":\"list\",\"expect\":{d}}}", .{size});
        try s.op("{{\"op\":\"read_path\",\"on\":\"list\",\"path\":[{{\"array_list_get\":{d}}}],\"as\":\"v\"}}", .{size - 1});
        try s.op("{{\"op\":\"read_uint\",\"on\":\"v\",\"expect\":{d}}}", .{size - 1});
        try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"clone-{d}\"}}}}}}],\"as\":\"list\"}}", .{size});
        try s.op("{{\"op\":\"count\",\"on\":\"list\",\"expect\":{d}}}", .{size + 1});
        try s.op("{{\"op\":\"read_path\",\"on\":\"list\",\"path\":[{{\"array_list_get\":{d}}}],\"as\":\"v\"}}", .{size});
        try s.op("{{\"op\":\"read_uint\",\"on\":\"v\",\"expect\":{d}}}", .{1000 + size});
    }
    try end(w);
}

// compaction of sorted trees, whose branches hold keys of their own

const SEPARATED_KEYS = 210;

/// a key as a script writes it, in order of i. they go in in that order, so a leaf that
/// fills up splits into 8 and 9, and every eighth key is a separator. those come in each
/// form a key can have: too long for a slot, exactly as long as a slot, one byte longer,
/// and short but with a zero byte in it, which is a byte record too.
fn separatedKey(buffer: []u8, i: u64) []const u8 {
    return (if (i % 8 != 0)
        (if (i % 3 == 0)
            std.fmt.bufPrint(buffer, "\"{d:0>3} is a key that is too long for a slot\"", .{i})
        else
            std.fmt.bufPrint(buffer, "\"{d:0>3}\"", .{i}))
    else switch ((i / 8) % 4) {
        0 => std.fmt.bufPrint(buffer, "\"{d:0>3} is a separator that is too long for a slot\"", .{i}),
        1 => std.fmt.bufPrint(buffer, "\"{d:0>3}eight\"", .{i}),
        2 => std.fmt.bufPrint(buffer, "\"{d:0>3}ninety\"", .{i}),
        else => std.fmt.bufPrint(buffer, "{{\"hex\":\"3{d}3{d}3{d}00\"}}", .{ i / 100, i / 10 % 10, i % 10 }),
    }) catch unreachable;
}

fn separatedPut(s: *S, i: u64, value: u64) !void {
    var buffer: [64]u8 = undefined;
    const key = separatedKey(&buffer, i);
    try s.write(GET_SORTED ++ ",{{\"sorted_map_get\":{{\"value\":{s}}}}},{{\"write\":{{\"uint\":{d}}}}}", .{ key, value });
    try s.write(GET_SORTED_SET ++ ",{{\"sorted_map_get\":{{\"key\":{s}}}}}", .{key});
}

fn separatedRemove(s: *S, i: u64) !void {
    var buffer: [64]u8 = undefined;
    const key = separatedKey(&buffer, i);
    try s.write(GET_SORTED ++ ",{{\"sorted_map_remove\":{s}}}", .{key});
    try s.write(GET_SORTED_SET ++ ",{{\"sorted_map_remove\":{s}}}", .{key});
}

/// every key, through the branches. `put_back` says if key 16 is back
fn checkSeparated(s: *S, count: u64, put_back: bool) !void {
    var buffer: [64]u8 = undefined;
    try s.op("{{\"op\":\"count\",\"on\":\"root\",\"expect\":1,\"note\":\"only the last moment\"}}", .{});
    try s.readMoment(0);
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"sorted\"}}}}}}],\"as\":\"sorted\"}}", .{});
    try s.op("{{\"op\":\"count\",\"on\":\"sorted\",\"expect\":{d}}}", .{count});
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"set\"}}}}}}],\"as\":\"set\"}}", .{});
    try s.op("{{\"op\":\"count\",\"on\":\"set\",\"expect\":{d}}}", .{count});
    for (0..SEPARATED_KEYS) |i| {
        const key = separatedKey(&buffer, i);
        const gone = i == 24 or i == 32 or (i >= 48 and i < 56) or (i == 16 and !put_back);
        if (gone) {
            try s.op("{{\"op\":\"read_path\",\"on\":\"sorted\",\"path\":[{{\"sorted_map_get\":{{\"value\":{s}}}}}],\"expect_null\":true}}", .{key});
            try s.op("{{\"op\":\"read_path\",\"on\":\"set\",\"path\":[{{\"sorted_map_get\":{{\"key\":{s}}}}}],\"expect_null\":true}}", .{key});
        } else {
            const value = if (i == 64) 1064 else if (i == 16) 2016 else i;
            try s.op("{{\"op\":\"read_path\",\"on\":\"sorted\",\"path\":[{{\"sorted_map_get\":{{\"value\":{s}}}}}],\"as\":\"v\"}}", .{key});
            try s.op("{{\"op\":\"read_uint\",\"on\":\"v\",\"expect\":{d}}}", .{value});
            try s.op("{{\"op\":\"read_path\",\"on\":\"set\",\"path\":[{{\"sorted_map_get\":{{\"key\":{s}}}}}],\"as\":\"k\"}}", .{key});
            try s.op("{{\"op\":\"read_bytes\",\"on\":\"k\",\"expect\":{s}}}", .{key});
        }
    }
}

fn compactSortedSeparators(w: *Io.Writer) !void {
    var s = try begin(w, "Compacting a sorted map and set three levels deep, whose branches hold keys of every form as separators. A removed key's record stays, as its separator still points at it, and that's all that does, so the compactor has to copy it. A key put back has a new record beside the separator's old one. A branch that split off keeps a key in its first separator, which nothing reads, and that's copied too.");
    var buffer: [64]u8 = undefined;

    try s.beginMoment();
    for (0..SEPARATED_KEYS) |i| try separatedPut(&s, i, i);
    try s.endMoment();

    // the separators stay, including 64's, which is also the first separator of the second
    // branch one level down. and 48 to 55 are a whole leaf, which stays, empty
    try s.beginMoment();
    for ([_]u64{ 16, 24, 32, 64 }) |i| try separatedRemove(&s, i);
    for (48..56) |i| try separatedRemove(&s, i);
    try s.endMoment();

    try s.beginMoment();
    try separatedPut(&s, 64, 1064);
    try s.endMoment();

    try s.op("{{\"op\":\"compact\",\"into\":\"target\",\"file_id\":\"00000000000000bb\",\"offset_map\":\"memory\"}}", .{});
    try s.op("{{\"op\":\"use\",\"name\":\"target\"}}", .{});
    // 210, then 12 gone, then one back
    try checkSeparated(&s, 199, false);

    // they're looked at when a walk starts from a key, or counts the keys before one. 16 is
    // gone, with 16 others before it. 48 to 55 are gone, and there's 45 keys before 56
    try s.op("{{\"op\":\"iterator\",\"on\":\"sorted\",\"from_key\":{s},\"as\":\"it\",\"note\":\"from a key that's gone, whose separator is still there\"}}", .{separatedKey(&buffer, 16)});
    try s.op("{{\"op\":\"next\",\"on\":\"it\",\"as\":\"e\",\"expect_null\":false}}", .{});
    try s.op("{{\"op\":\"read_key_value_pair\",\"on\":\"e\",\"key_as\":\"k\"}}", .{});
    try s.op("{{\"op\":\"read_bytes\",\"on\":\"k\",\"expect\":{s}}}", .{separatedKey(&buffer, 17)});
    try s.op("{{\"op\":\"iterator\",\"on\":\"set\",\"from_key\":{s},\"as\":\"it\",\"note\":\"from an empty leaf\"}}", .{separatedKey(&buffer, 48)});
    try s.op("{{\"op\":\"next\",\"on\":\"it\",\"as\":\"e\",\"expect_null\":false}}", .{});
    try s.op("{{\"op\":\"read_bytes\",\"on\":\"e\",\"expect\":{s}}}", .{separatedKey(&buffer, 56)});
    try s.op("{{\"op\":\"rank\",\"on\":\"sorted\",\"key\":{s},\"expect\":16}}", .{separatedKey(&buffer, 16)});
    try s.op("{{\"op\":\"rank\",\"on\":\"set\",\"key\":{s},\"expect\":45}}", .{separatedKey(&buffer, 56)});

    // and written to, where a new key has to find its way past the separators
    try s.beginMoment();
    try separatedPut(&s, 16, 2016);
    try s.write(GET_SORTED ++ ",{{\"sorted_map_get\":{{\"value\":\"016 and just after it\"}}}},{{\"write\":{{\"uint\":3016}}}}", .{});
    try s.write(GET_SORTED_SET ++ ",{{\"sorted_map_get\":{{\"key\":\"016 and just after it\"}}}}", .{});
    try s.endMoment();

    // the target is a source like any other. nothing about its separators gives it away
    try s.op("{{\"op\":\"compact\",\"into\":\"again\",\"file_id\":\"00000000000000bc\",\"offset_map\":\"memory\"}}", .{});
    try s.op("{{\"op\":\"use\",\"name\":\"again\"}}", .{});
    try checkSeparated(&s, 201, true);
    try end(w);
}

const REMOVED_SEPARATOR_KEYS = 150;

/// in order of i, and too long for a slot. they go in in that order, so every eighth is a
/// separator, and key 64 is also the first separator of the branch that splits off, as it's
/// where the 17th leaf's split divides the root
fn ascendingLongKey(buffer: []u8, i: u64) []const u8 {
    return std.fmt.bufPrint(buffer, "{d:0>3} is a key that is too long for a slot", .{i}) catch unreachable;
}

fn checkRemovedSeparators(s: *S, put_back: bool) !void {
    var buffer: [64]u8 = undefined;
    try s.op("{{\"op\":\"count\",\"on\":\"root\",\"expect\":1,\"note\":\"only the last moment\"}}", .{});
    try s.readMoment(0);
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"sorted\"}}}}}}],\"as\":\"sorted\"}}", .{});
    try s.op("{{\"op\":\"count\",\"on\":\"sorted\",\"expect\":{d}}}", .{@as(u64, if (put_back) 150 else 132)});
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"set\"}}}}}}],\"as\":\"set\"}}", .{});
    try s.op("{{\"op\":\"count\",\"on\":\"set\",\"expect\":{d}}}", .{@as(u64, if (put_back) 150 else 132)});
    for (0..REMOVED_SEPARATOR_KEYS) |i| {
        const key = ascendingLongKey(&buffer, i);
        const removed = i > 0 and i % 8 == 0;
        if (removed and !put_back) {
            try s.op("{{\"op\":\"read_path\",\"on\":\"sorted\",\"path\":[{{\"sorted_map_get\":{{\"value\":\"{s}\"}}}}],\"expect_null\":true}}", .{key});
            try s.op("{{\"op\":\"read_path\",\"on\":\"set\",\"path\":[{{\"sorted_map_get\":{{\"key\":\"{s}\"}}}}],\"expect_null\":true}}", .{key});
        } else {
            try s.op("{{\"op\":\"read_path\",\"on\":\"sorted\",\"path\":[{{\"sorted_map_get\":{{\"value\":\"{s}\"}}}}],\"as\":\"v\"}}", .{key});
            try s.op("{{\"op\":\"read_uint\",\"on\":\"v\",\"expect\":{d}}}", .{if (removed) 2000 + i else i});
            try s.op("{{\"op\":\"read_path\",\"on\":\"set\",\"path\":[{{\"sorted_map_get\":{{\"key\":\"{s}\"}}}}],\"as\":\"k\"}}", .{key});
            try s.op("{{\"op\":\"read_bytes\",\"on\":\"k\",\"expect\":\"{s}\"}}", .{key});
        }
    }
}

fn compactSortedRemovedSeparators(w: *Io.Writer) !void {
    var s = try begin(w, "Compacting a sorted map and set three levels deep, after removing the key of every separator, so that a branch is all that reaches any of those records. One of them is in the first separator of a branch that split off, which nothing reads, and that branch is visited before the root that has the same record, so looking it up isn't enough. Then the keys are put back in the target, each with a new record, and the target is compacted, so that both records are there.");
    var buffer: [64]u8 = undefined;

    try s.beginMoment();
    for (0..REMOVED_SEPARATOR_KEYS) |i| {
        const key = ascendingLongKey(&buffer, i);
        try s.write(GET_SORTED ++ ",{{\"sorted_map_get\":{{\"value\":\"{s}\"}}}},{{\"write\":{{\"uint\":{d}}}}}", .{ key, i });
        try s.write(GET_SORTED_SET ++ ",{{\"sorted_map_get\":{{\"key\":\"{s}\"}}}}", .{key});
    }
    try s.endMoment();

    try s.beginMoment();
    for (0..REMOVED_SEPARATOR_KEYS) |i| {
        if (i == 0 or i % 8 != 0) continue;
        const key = ascendingLongKey(&buffer, i);
        try s.write(GET_SORTED ++ ",{{\"sorted_map_remove\":\"{s}\"}}", .{key});
        try s.write(GET_SORTED_SET ++ ",{{\"sorted_map_remove\":\"{s}\"}}", .{key});
    }
    try s.endMoment();

    try s.op("{{\"op\":\"compact\",\"into\":\"target\",\"file_id\":\"00000000000000bb\",\"offset_map\":\"memory\"}}", .{});
    try s.op("{{\"op\":\"use\",\"name\":\"target\"}}", .{});
    try checkRemovedSeparators(&s, false);

    // starting from each side of the first separator of the branch that split off
    try s.op("{{\"op\":\"iterator\",\"on\":\"sorted\",\"from_key\":\"{s}\",\"as\":\"it\"}}", .{ascendingLongKey(&buffer, 64)});
    try s.op("{{\"op\":\"next\",\"on\":\"it\",\"as\":\"e\",\"expect_null\":false}}", .{});
    try s.op("{{\"op\":\"read_key_value_pair\",\"on\":\"e\",\"key_as\":\"k\"}}", .{});
    try s.op("{{\"op\":\"read_bytes\",\"on\":\"k\",\"expect\":\"{s}\"}}", .{ascendingLongKey(&buffer, 65)});
    // 64 keys come before it, less the 7 separators' keys among them
    try s.op("{{\"op\":\"rank\",\"on\":\"set\",\"key\":\"{s}\",\"expect\":57}}", .{ascendingLongKey(&buffer, 64)});

    try s.beginMoment();
    for (0..REMOVED_SEPARATOR_KEYS) |i| {
        if (i == 0 or i % 8 != 0) continue;
        const key = ascendingLongKey(&buffer, i);
        try s.write(GET_SORTED ++ ",{{\"sorted_map_get\":{{\"value\":\"{s}\"}}}},{{\"write\":{{\"uint\":{d}}}}}", .{ key, 2000 + i });
        try s.write(GET_SORTED_SET ++ ",{{\"sorted_map_get\":{{\"key\":\"{s}\"}}}}", .{key});
    }
    try s.endMoment();

    try s.op("{{\"op\":\"compact\",\"into\":\"again\",\"file_id\":\"00000000000000bc\",\"offset_map\":\"memory\"}}", .{});
    try s.op("{{\"op\":\"use\",\"name\":\"again\"}}", .{});
    try checkRemovedSeparators(&s, true);
    try end(w);
}

/// too long for a slot, every one of them, and in no order
fn writeLongKey(buffer: []u8, i: u64) []const u8 {
    return std.fmt.bufPrint(buffer, "a sorted key that is too long for a slot {d:0>4}", .{(i * 7919) % 1000}) catch unreachable;
}

fn longPut(s: *S, comptime map: []const u8, comptime set: []const u8, i: u64, value: u64) !void {
    var buffer: [64]u8 = undefined;
    const key = writeLongKey(&buffer, i);
    try s.write("{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"" ++ map ++ "\"}}}}}},{{\"sorted_map_init\":{{}}}},{{\"sorted_map_get\":{{\"value\":\"{s}\"}}}},{{\"write\":{{\"uint\":{d}}}}}", .{ key, value });
    try s.write("{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"" ++ set ++ "\"}}}}}},{{\"sorted_map_init\":{{\"set\":true}}}},{{\"sorted_map_get\":{{\"key\":\"{s}\"}}}}", .{key});
}

fn longRemove(s: *S, i: u64) !void {
    var buffer: [64]u8 = undefined;
    const key = writeLongKey(&buffer, i);
    try s.write(GET_SORTED ++ ",{{\"sorted_map_remove\":\"{s}\"}}", .{key});
    try s.write(GET_SORTED_SET ++ ",{{\"sorted_map_remove\":\"{s}\"}}", .{key});
}

fn cloneSorted(s: *S, comptime key: []const u8, comptime clone_key: []const u8) !void {
    try s.op("{{\"op\":\"read_path_slot\",\"on\":\"m\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"" ++ key ++ "\"}}}}}}],\"as\":\"original\"}}", .{});
    try s.write("{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"" ++ clone_key ++ "\"}}}}}},{{\"write\":{{\"slot\":{{\"var\":\"original\"}}}}}}", .{});
}

fn checkLong(s: *S, comptime map: []const u8, comptime set: []const u8, count: u64, comptime only_from: u64, comptime only_to: u64) !void {
    var buffer: [64]u8 = undefined;
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"" ++ map ++ "\"}}}}}}],\"as\":\"sorted\"}}", .{});
    try s.op("{{\"op\":\"count\",\"on\":\"sorted\",\"expect\":{d}}}", .{count});
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"" ++ set ++ "\"}}}}}}],\"as\":\"set\"}}", .{});
    try s.op("{{\"op\":\"count\",\"on\":\"set\",\"expect\":{d}}}", .{count});
    for (0..340) |i| {
        const key = writeLongKey(&buffer, i);
        const there = if (i < 300) i < 100 or i >= 140 else i >= only_from and i < only_to;
        if (there) {
            const value = if (i < 300 and i % 3 == 0) 1000 + i / 3 else i;
            try s.op("{{\"op\":\"read_path\",\"on\":\"sorted\",\"path\":[{{\"sorted_map_get\":{{\"value\":\"{s}\"}}}}],\"as\":\"v\"}}", .{key});
            try s.op("{{\"op\":\"read_uint\",\"on\":\"v\",\"expect\":{d}}}", .{value});
            try s.op("{{\"op\":\"read_path\",\"on\":\"set\",\"path\":[{{\"sorted_map_get\":{{\"key\":\"{s}\"}}}}],\"as\":\"k\"}}", .{key});
            try s.op("{{\"op\":\"read_bytes\",\"on\":\"k\",\"expect\":\"{s}\"}}", .{key});
        } else {
            try s.op("{{\"op\":\"read_path\",\"on\":\"sorted\",\"path\":[{{\"sorted_map_get\":{{\"value\":\"{s}\"}}}}],\"expect_null\":true}}", .{key});
            try s.op("{{\"op\":\"read_path\",\"on\":\"set\",\"path\":[{{\"sorted_map_get\":{{\"key\":\"{s}\"}}}}],\"expect_null\":true}}", .{key});
        }
    }
}

fn compactSortedHistory(w: *Io.Writer) !void {
    var s = try begin(w, "Compacting sorted maps and sets three levels deep, with every key a byte record, after a history that changed them: values replaced, keys removed, clones that share nodes with what they were made from and then go their own ways, and a sorted map inside another. The records are all over the source, and in the target each is once, where the first thing that reaches it put it.");
    var buffer: [64]u8 = undefined;

    try s.beginMoment();
    for (0..300) |i| try longPut(&s, "sorted", "set", i, i);
    try s.endMoment();

    // a new value copies the pair and the leaf, and not the key's record, and a separator
    // that was made from it goes on pointing there
    try s.beginMoment();
    for (0..100) |i| {
        try s.write(GET_SORTED ++ ",{{\"sorted_map_get\":{{\"value\":\"{s}\"}}}},{{\"write\":{{\"uint\":{d}}}}}", .{ writeLongKey(&buffer, i * 3), 1000 + i });
    }
    for (100..140) |i| try longRemove(&s, i);
    try s.endMoment();

    try s.beginMoment();
    try cloneSorted(&s, "sorted", "sorted_clone");
    try cloneSorted(&s, "set", "set_clone");
    for (300..320) |i| try longPut(&s, "sorted_clone", "set_clone", i, i);
    for (320..340) |i| try longPut(&s, "sorted", "set", i, i);
    for (0..2) |outer| {
        for (0..20) |i| {
            var inner_buffer: [64]u8 = undefined;
            try s.write("{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"outer\"}}}}}},{{\"sorted_map_init\":{{}}}},{{\"sorted_map_get\":{{\"value\":\"{s}\"}}}},{{\"sorted_map_init\":{{}}}},{{\"sorted_map_get\":{{\"value\":\"{s}\"}}}},{{\"write\":{{\"uint\":{d}}}}}", .{ writeLongKey(&buffer, outer), writeLongKey(&inner_buffer, 500 + i), i });
        }
    }
    try s.endMoment();

    try s.op("{{\"op\":\"compact\",\"into\":\"target\",\"file_id\":\"00000000000000bb\",\"offset_map\":\"memory\"}}", .{});
    try s.op("{{\"op\":\"use\",\"name\":\"target\"}}", .{});
    try s.op("{{\"op\":\"count\",\"on\":\"root\",\"expect\":1,\"note\":\"only the last moment\"}}", .{});
    try s.readMoment(0);
    // 300 - 40, then 20 more in each
    try checkLong(&s, "sorted", "set", 280, 320, 340);
    try checkLong(&s, "sorted_clone", "set_clone", 280, 300, 320);
    for (0..2) |outer| {
        try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"outer\"}}}}}},{{\"sorted_map_get\":{{\"value\":\"{s}\"}}}}],\"as\":\"inner\"}}", .{writeLongKey(&buffer, outer)});
        try s.op("{{\"op\":\"count\",\"on\":\"inner\",\"expect\":20}}", .{});
        try s.op("{{\"op\":\"read_path\",\"on\":\"inner\",\"path\":[{{\"sorted_map_get\":{{\"value\":\"{s}\"}}}}],\"as\":\"v\"}}", .{writeLongKey(&buffer, 519)});
        try s.op("{{\"op\":\"read_uint\",\"on\":\"v\",\"expect\":19}}", .{});
    }

    // and it goes on. what's put back gets a new record, and the separators stay as they were
    try s.beginMoment();
    for (340..360) |i| try longPut(&s, "sorted", "set", i, i);
    for (100..110) |i| try longPut(&s, "sorted", "set", i, i);
    for (0..10) |i| try longRemove(&s, i);
    try s.endMoment();
    try s.readMoment(-1);
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"sorted\"}}}}}}],\"as\":\"sorted\"}}", .{});
    try s.op("{{\"op\":\"count\",\"on\":\"sorted\",\"expect\":300}}", .{});
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"set\"}}}}}}],\"as\":\"set\"}}", .{});
    try s.op("{{\"op\":\"count\",\"on\":\"set\",\"expect\":300}}", .{});
    try s.op("{{\"op\":\"read_path\",\"on\":\"sorted\",\"path\":[{{\"sorted_map_get\":{{\"value\":\"{s}\"}}}}],\"as\":\"v\"}}", .{writeLongKey(&buffer, 105)});
    try s.op("{{\"op\":\"read_uint\",\"on\":\"v\",\"expect\":105}}", .{});
    try s.op("{{\"op\":\"read_path\",\"on\":\"sorted\",\"path\":[{{\"sorted_map_get\":{{\"value\":\"{s}\"}}}}],\"expect_null\":true}}", .{writeLongKey(&buffer, 5)});
    try s.op("{{\"op\":\"read_path\",\"on\":\"set\",\"path\":[{{\"sorted_map_get\":{{\"key\":\"{s}\"}}}}],\"as\":\"k\"}}", .{writeLongKey(&buffer, 359)});
    try s.op("{{\"op\":\"read_bytes\",\"on\":\"k\",\"expect\":\"{s}\"}}", .{writeLongKey(&buffer, 359)});
    try end(w);
}

// replication

/// a replica sends its state, and the source sends back what it doesn't have yet. `first`
/// says it isn't a replica of this source yet, so it's replaced.
fn sync(s: *S, comptime source: []const u8, comptime replica: []const u8, first: bool) !void {
    try s.op("{{\"op\":\"use\",\"name\":\"" ++ replica ++ "\"}}", .{});
    try s.op("{{\"op\":\"committed_size\",\"as\":\"have\"}}", .{});
    try s.op("{{\"op\":\"replica_state\",\"as\":\"state\"}}", .{});
    try s.op("{{\"op\":\"use\",\"name\":\"" ++ source ++ "\"}}", .{});
    if (first) {
        try s.op("{{\"op\":\"replication_start\",\"state\":\"state\",\"as\":\"start\",\"expect\":0}}", .{});
    } else {
        try s.op("{{\"op\":\"replication_start\",\"state\":\"state\",\"as\":\"start\",\"expect\":{{\"var\":\"have\"}}}}", .{});
    }
    try s.op("{{\"op\":\"committed_size\",\"as\":\"end\"}}", .{});
    try s.op("{{\"op\":\"read_committed\",\"start\":{{\"var\":\"start\"}},\"end\":{{\"var\":\"end\"}},\"as\":\"sent\"}}", .{});
    try s.op("{{\"op\":\"use\",\"name\":\"" ++ replica ++ "\"}}", .{});
    try s.op("{{\"op\":\"apply_replicated\",\"start\":{{\"var\":\"start\"}},\"bytes\":\"sent\"}}", .{});
    try s.op("{{\"op\":\"committed_size\",\"expect\":{{\"var\":\"end\"}}}}", .{});
    // the expected files only say how a database ended up, so this is what says how each
    // sync left it: all of what the two have committed is the same
    try s.op("{{\"op\":\"read_committed\",\"start\":0,\"end\":{{\"var\":\"end\"}},\"as\":\"from_replica\"}}", .{});
    try s.op("{{\"op\":\"use\",\"name\":\"" ++ source ++ "\"}}", .{});
    try s.op("{{\"op\":\"read_committed\",\"start\":0,\"end\":{{\"var\":\"end\"}},\"as\":\"from_source\",\"expect_same\":\"from_replica\"}}", .{});
}

fn replicateHistory(w: *Io.Writer) !void {
    var s = try begin(w, "Replicating a history long enough for its array list to grow to three levels, with a failed transaction every so often and a slice that rolls the history back. The first sync replaces the replica, and the others only send what's new. Then a compacted copy of the source, which is a new file, gets a replica of its own.");
    try s.op("{{\"op\":\"create_database\",\"name\":\"replica\",\"file_id\":\"00000000000000cc\"}}", .{});
    try s.op("{{\"op\":\"read_committed\",\"start\":0,\"end\":57,\"as\":\"new_database\",\"note\":\"even a new database can be sent\"}}", .{});
    try sync(&s, "main", "replica", true);

    for (0..300) |i| {
        if (i == 200) {
            try s.op("{{\"op\":\"write_path\",\"on\":\"root\",\"path\":[\"array_list_init\",{{\"array_list_slice\":{{\"size\":150}}}}],\"note\":\"rolling the history back\"}}", .{});
        } else {
            try s.beginMoment();
            try s.write("{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"key-{d}\"}}}}}},{{\"write\":{{\"uint\":{d}}}}}", .{ i, i });
            try s.write("{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"list\"}}}}}},\"array_list_init\",\"array_list_append\",{{\"write\":{{\"uint\":{d}}}}}", .{i});
            if (i % 50 == 25) {
                try s.op("{{\"op\":\"fail\"}}", .{});
                try s.close("]}}],\"expect_error\":\"ScriptAbort\"}");
            } else {
                try s.endMoment();
            }
        }
        // each one for a while, and then several at a time
        if (i < 40 or i % 7 == 0 or i == 200 or i == 299) try sync(&s, "main", "replica", false);
    }

    // 196 moments before the slice, cut to 150, and 97 after it
    try s.op("{{\"op\":\"use\",\"name\":\"replica\"}}", .{});
    try s.op("{{\"op\":\"close\"}}", .{});
    try s.op("{{\"op\":\"reopen\",\"note\":\"it can be opened as a database of its own\"}}", .{});
    try s.op("{{\"op\":\"count\",\"on\":\"root\",\"expect\":247}}", .{});
    try s.readMoment(-1);
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"key-299\"}}}}}}],\"as\":\"v\"}}", .{});
    try s.op("{{\"op\":\"read_uint\",\"on\":\"v\",\"expect\":299}}", .{});
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"key-180\"}}}}}}],\"expect_null\":true,\"note\":\"from what the slice took back\"}}", .{});
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"key-149\"}}}}}}],\"as\":\"v\"}}", .{});
    try s.op("{{\"op\":\"read_uint\",\"on\":\"v\",\"expect\":149}}", .{});
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"key-25\"}}}}}}],\"expect_null\":true,\"note\":\"from a transaction that failed\"}}", .{});
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"list\"}}}}}}],\"as\":\"list\"}}", .{});
    try s.op("{{\"op\":\"count\",\"on\":\"list\",\"expect\":247}}", .{});

    // a compacted database is a new file, so a replica of it starts from the beginning
    try s.op("{{\"op\":\"use\",\"name\":\"main\"}}", .{});
    try s.op("{{\"op\":\"compact\",\"into\":\"compacted\",\"file_id\":\"00000000000000dd\",\"offset_map\":\"memory\"}}", .{});
    try s.op("{{\"op\":\"create_database\",\"name\":\"compacted_replica\",\"file_id\":\"00000000000000ee\"}}", .{});
    try sync(&s, "compacted", "compacted_replica", true);
    try s.op("{{\"op\":\"read_path_slot\",\"on\":\"root\",\"path\":[{{\"array_list_get\":-1}}],\"as\":\"last\"}}", .{});
    try s.op("{{\"op\":\"write_path\",\"on\":\"root\",\"path\":[\"array_list_init\",\"array_list_append\",{{\"write\":{{\"slot\":{{\"var\":\"last\"}}}}}}],\"note\":\"and it can keep receiving transactions\"}}", .{});
    try sync(&s, "compacted", "compacted_replica", false);
    try s.op("{{\"op\":\"use\",\"name\":\"compacted_replica\"}}", .{});
    try s.op("{{\"op\":\"count\",\"on\":\"root\",\"expect\":2}}", .{});
    try s.readMoment(-1);
    try s.op("{{\"op\":\"read_path\",\"on\":\"moment\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"key-299\"}}}}}}],\"as\":\"v\"}}", .{});
    try s.op("{{\"op\":\"read_uint\",\"on\":\"v\",\"expect\":299}}", .{});
    try end(w);
}

fn replicateRoots(w: *Io.Writer) !void {
    var s = try begin(w, "Replicating roots that aren't lists: a map with a hundred keys, grouped writes, a failed transaction, a nested write cursor kept past its transaction, and the other kinds of root. The replica is reopened and read, and compacted, and that gets a replica of its own.");
    try s.op("{{\"op\":\"create_database\",\"name\":\"replica\",\"file_id\":\"00000000000000cc\"}}", .{});
    try s.op("{{\"op\":\"write_path\",\"on\":\"root\",\"path\":[{{\"hash_map_init\":{{}}}}]}}", .{});
    try s.op("{{\"op\":\"committed_size\",\"as\":\"before\"}}", .{});
    try s.op("{{\"op\":\"write_path\",\"on\":\"root\",\"path\":[{{\"hash_map_init\":{{}}}}],\"note\":\"initializing an initialized root doesn't start a transaction\"}}", .{});
    try s.op("{{\"op\":\"committed_size\",\"expect\":{{\"var\":\"before\"}}}}", .{});
    try s.op("{{\"op\":\"write_path\",\"on\":\"root\",\"path\":[\"array_list_init\"],\"expect_error\":\"UnexpectedTag\",\"note\":\"nor can it become another type\"}}", .{});
    try s.op("{{\"op\":\"committed_size\",\"expect\":{{\"var\":\"before\"}}}}", .{});
    try sync(&s, "main", "replica", true);

    for (0..100) |i| {
        try s.op("{{\"op\":\"write_path\",\"on\":\"root\",\"path\":[{{\"hash_map_init\":{{}}}},{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"key-{d}\"}}}}}},{{\"write\":{{\"uint\":{d}}}}}]}}", .{ i, i });
        if (i == 50) try s.op("{{\"op\":\"write_path\",\"on\":\"root\",\"path\":[{{\"hash_map_init\":{{}}}},{{\"hash_map_remove\":{{\"sha1\":\"key-25\"}}}}]}}", .{});
        if (i % 10 == 9) try sync(&s, "main", "replica", false);
    }

    try s.op("{{\"op\":\"write_path\",\"on\":\"root\",\"path\":[{{\"hash_map_init\":{{}}}},{{\"hash_map_get\":{{\"key\":{{\"sha1\":\"key-1\"}}}}}},{{\"write\":{{\"bytes\":\"key-1\"}}}}]}}", .{});
    try s.open("{{\"op\":\"write_path\",\"on\":\"root\",\"path\":[{{\"hash_map_init\":{{}}}},{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"inner\"}}}}}},{{\"ctx\":{{\"as\":\"c\",\"ops\":[", .{});
    try s.op("{{\"op\":\"write_path\",\"on\":\"c\",\"path\":[{{\"hash_map_init\":{{}}}}],\"as\":\"c\"}}", .{});
    try s.op("{{\"op\":\"write_path\",\"on\":\"c\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"foo\"}}}}}},{{\"write\":{{\"bytes\":\"foo\"}}}}]}}", .{});
    try s.op("{{\"op\":\"write_path\",\"on\":\"c\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"list\"}}}}}},\"array_list_init\",\"array_list_append\",{{\"write\":{{\"uint\":1}}}}]}}", .{});
    try s.op("{{\"op\":\"write_path\",\"on\":\"c\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"list\"}}}}}},\"array_list_init\",\"array_list_append\",{{\"write\":{{\"uint\":2}}}}]}}", .{});
    try s.close("]}}]}");
    try sync(&s, "main", "replica", false);

    // a failed batch leaves nothing behind, and a good one is one commit
    try s.op("{{\"op\":\"committed_size\",\"as\":\"before\"}}", .{});
    for ([_]bool{ true, false }) |fails| {
        try s.open("{{\"op\":\"run_context\",\"ctx\":{{\"as\":\"c\",\"ops\":[", .{});
        try s.op("{{\"op\":\"write_path\",\"on\":\"c\",\"path\":[{{\"hash_map_init\":{{}}}}],\"as\":\"c\"}}", .{});
        for (0..100) |i| try s.op("{{\"op\":\"write_path\",\"on\":\"c\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"batch-{d}\"}}}}}},{{\"write\":{{\"uint\":{d}}}}}]}}", .{ i, i });
        if (fails) {
            try s.op("{{\"op\":\"fail\"}}", .{});
            try s.close("]},\"expect_error\":\"ScriptAbort\"}");
            try s.op("{{\"op\":\"committed_size\",\"expect\":{{\"var\":\"before\"}}}}", .{});
            try s.op("{{\"op\":\"read_path\",\"on\":\"root\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"batch-0\"}}}}}}],\"expect_null\":true}}", .{});
        } else {
            try s.close("]}}");
        }
    }
    try sync(&s, "main", "replica", false);

    try s.op("{{\"op\":\"write_path\",\"on\":\"root\",\"path\":[{{\"hash_map_init\":{{}}}},{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"late\"}}}}}}],\"as\":\"late\",\"note\":\"a nested write cursor can't be written to after its transaction\"}}", .{});
    try s.op("{{\"op\":\"write\",\"on\":\"late\",\"data\":{{\"uint\":1}},\"expect_error\":\"ExpectedTxStart\"}}", .{});
    try sync(&s, "main", "replica", false);

    try s.op("{{\"op\":\"use\",\"name\":\"replica\"}}", .{});
    try s.op("{{\"op\":\"close\"}}", .{});
    try s.op("{{\"op\":\"reopen\"}}", .{});
    try s.op("{{\"op\":\"read_path\",\"on\":\"root\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"key-99\"}}}}}}],\"as\":\"v\"}}", .{});
    try s.op("{{\"op\":\"read_uint\",\"on\":\"v\",\"expect\":99}}", .{});
    try s.op("{{\"op\":\"read_path\",\"on\":\"root\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"key-25\"}}}}}}],\"expect_null\":true}}", .{});
    try s.op("{{\"op\":\"read_path\",\"on\":\"root\",\"path\":[{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"inner\"}}}}}},{{\"hash_map_get\":{{\"value\":{{\"sha1\":\"list\"}}}}}},{{\"array_list_get\":-1}}],\"as\":\"v\"}}", .{});
    try s.op("{{\"op\":\"read_uint\",\"on\":\"v\",\"expect\":2}}", .{});

    // a replica can be compacted like anything else, and what that makes can be replicated
    try s.op("{{\"op\":\"compact\",\"into\":\"compacted\",\"file_id\":\"00000000000000dd\",\"offset_map\":\"memory\"}}", .{});
    try s.op("{{\"op\":\"create_database\",\"name\":\"compacted_replica\",\"file_id\":\"00000000000000ee\"}}", .{});
    try sync(&s, "compacted", "compacted_replica", true);

    // the other kinds of root, for which a replica is no different
    try s.op("{{\"op\":\"create_database\",\"name\":\"s_list\",\"file_id\":\"0000000000000011\"}}", .{});
    try s.op("{{\"op\":\"create_database\",\"name\":\"r_list\",\"file_id\":\"0000000000000012\"}}", .{});
    try s.op("{{\"op\":\"use\",\"name\":\"s_list\"}}", .{});
    try s.op("{{\"op\":\"write_path\",\"on\":\"root\",\"path\":[\"array_list_init\",\"array_list_append\",{{\"write\":{{\"uint\":1}}}}]}}", .{});
    try sync(&s, "s_list", "r_list", true);
    try s.op("{{\"op\":\"write_path\",\"on\":\"root\",\"path\":[\"array_list_init\",\"array_list_append\",{{\"write\":{{\"uint\":2}}}}]}}", .{});
    try sync(&s, "s_list", "r_list", false);

    try s.op("{{\"op\":\"create_database\",\"name\":\"s_scalar\",\"file_id\":\"0000000000000021\"}}", .{});
    try s.op("{{\"op\":\"create_database\",\"name\":\"r_scalar\",\"file_id\":\"0000000000000022\"}}", .{});
    try s.op("{{\"op\":\"use\",\"name\":\"s_scalar\"}}", .{});
    try s.op("{{\"op\":\"write\",\"on\":\"root\",\"data\":{{\"uint\":42}}}}", .{});
    try sync(&s, "s_scalar", "r_scalar", true);
    try s.op("{{\"op\":\"write\",\"on\":\"root\",\"data\":{{\"bytes\":\"this is too long to fit in a slot\"}}}}", .{});
    try sync(&s, "s_scalar", "r_scalar", false);
    try s.op("{{\"op\":\"write\",\"on\":\"root\",\"data\":{{\"slot\":null}}}}", .{});
    try sync(&s, "s_scalar", "r_scalar", false);
    try s.op("{{\"op\":\"use\",\"name\":\"r_scalar\"}}", .{});
    try s.op("{{\"op\":\"slot\",\"on\":\"root\",\"expect\":{{\"tag\":\"none\",\"full\":true}}}}", .{});

    try s.op("{{\"op\":\"create_database\",\"name\":\"s_set\",\"file_id\":\"0000000000000031\"}}", .{});
    try s.op("{{\"op\":\"create_database\",\"name\":\"r_set\",\"file_id\":\"0000000000000032\"}}", .{});
    try s.op("{{\"op\":\"use\",\"name\":\"s_set\"}}", .{});
    try s.op("{{\"op\":\"write_path\",\"on\":\"root\",\"path\":[{{\"hash_map_init\":{{\"set\":true}}}},{{\"hash_map_get\":{{\"key\":{{\"sha1\":\"a\"}}}}}},{{\"write\":{{\"bytes\":\"a\"}}}}]}}", .{});
    try sync(&s, "s_set", "r_set", true);

    try s.op("{{\"op\":\"create_database\",\"name\":\"s_sorted\",\"file_id\":\"0000000000000041\"}}", .{});
    try s.op("{{\"op\":\"create_database\",\"name\":\"r_sorted\",\"file_id\":\"0000000000000042\"}}", .{});
    try s.op("{{\"op\":\"use\",\"name\":\"s_sorted\"}}", .{});
    try s.op("{{\"op\":\"write_path\",\"on\":\"root\",\"path\":[{{\"sorted_map_init\":{{}}}},{{\"sorted_map_get\":{{\"value\":\"b\"}}}},{{\"write\":{{\"uint\":2}}}}]}}", .{});
    try sync(&s, "s_sorted", "r_sorted", true);
    try s.op("{{\"op\":\"write_path\",\"on\":\"root\",\"path\":[{{\"sorted_map_init\":{{}}}},{{\"sorted_map_get\":{{\"value\":\"a\"}}}},{{\"write\":{{\"uint\":1}}}}]}}", .{});
    try sync(&s, "s_sorted", "r_sorted", false);
    try s.op("{{\"op\":\"use\",\"name\":\"r_sorted\"}}", .{});
    try s.op("{{\"op\":\"rank\",\"on\":\"root\",\"key\":\"b\",\"expect\":1}}", .{});

    try s.op("{{\"op\":\"create_database\",\"name\":\"s_linked\",\"file_id\":\"0000000000000051\"}}", .{});
    try s.op("{{\"op\":\"create_database\",\"name\":\"r_linked\",\"file_id\":\"0000000000000052\"}}", .{});
    try s.op("{{\"op\":\"use\",\"name\":\"s_linked\"}}", .{});
    try s.op("{{\"op\":\"write_path\",\"on\":\"root\",\"path\":[\"linked_array_list_init\",\"linked_array_list_append\",{{\"write\":{{\"uint\":1}}}}]}}", .{});
    try sync(&s, "s_linked", "r_linked", true);
    try s.op("{{\"op\":\"write_path\",\"on\":\"root\",\"path\":[\"linked_array_list_init\",{{\"linked_array_list_insert\":0}},{{\"write\":{{\"uint\":0}}}}]}}", .{});
    try sync(&s, "s_linked", "r_linked", false);
    try s.op("{{\"op\":\"use\",\"name\":\"r_linked\"}}", .{});
    try s.op("{{\"op\":\"count\",\"on\":\"root\",\"expect\":2}}", .{});
    try end(w);
}

const Script = struct { name: []const u8, write: *const fn (*Io.Writer) anyerror!void };

// a file cut off while it was being created (92a926e)

/// the lengths at which a database created again is given no hash ID, so that it has zeros
fn withoutHashId(length: u64, comptime version: u16) bool {
    return if (version == 2) length == 20 or length == 32 or length == 57 else length == 20 or length == 37 or length == 62;
}

/// the database just created again is exactly a new one with that file ID and hash ID
fn sameAsNew(s: *S, length: u64, comptime version: u16) !void {
    try s.op("{{\"op\":\"committed_size\",\"expect\":57}}", .{});
    try s.op("{{\"op\":\"use\",\"name\":\"{s}\"}}", .{if (withoutHashId(length, version)) "new_without_hash_id" else "new_with_hash_id"});
    try s.op("{{\"op\":\"read_committed\",\"start\":0,\"end\":57,\"as\":\"new\"}}", .{});
    try s.op("{{\"op\":\"use\",\"name\":\"main\"}}", .{});
    try s.op("{{\"op\":\"read_committed\",\"start\":0,\"end\":57,\"as\":\"got\",\"expect_same\":\"new\"}}", .{});
}

fn reopenCut(s: *S, length: u64, comptime version: u16) !void {
    if (length < 20) {
        try s.op("{{\"op\":\"reopen\",\"file_id\":\"00000000000000c2\",\"hash_id\":\"sha1\",\"expect_error\":\"EndOfStream\",\"note\":\"{d} bytes: not even the database header\"}}", .{length});
    } else if (withoutHashId(length, version)) {
        try s.op("{{\"op\":\"reopen\",\"file_id\":\"00000000000000c2\",\"note\":\"{d} bytes, created again, and with no hash ID given, it has zeros\"}}", .{length});
    } else {
        try s.op("{{\"op\":\"reopen\",\"file_id\":\"00000000000000c2\",\"hash_id\":\"sha1\",\"note\":\"{d} bytes, created again\"}}", .{length});
    }
    if (length >= 20) try sameAsNew(s, length, version);
}

/// what a file without a first commit that's bigger than a new database does once it's open
fn withoutFirstCommit(s: *S) !void {
    try s.op("{{\"op\":\"committed_size\",\"expect_error\":\"InvalidDatabase\"}}", .{});
    try s.op("{{\"op\":\"replica_state\",\"as\":\"state\",\"note\":\"zero and zero\"}}", .{});
    try s.op("{{\"op\":\"use\",\"name\":\"new_with_hash_id\"}}", .{});
    try s.op("{{\"op\":\"replication_start\",\"state\":\"state\",\"expect\":0}}", .{});
    try s.op("{{\"op\":\"use\",\"name\":\"main\"}}", .{});
    try s.op("{{\"op\":\"read_path\",\"on\":\"root\",\"path\":[],\"expect_error\":\"InvalidDatabase\"}}", .{});
    try s.op("{{\"op\":\"write\",\"on\":\"root\",\"data\":{{\"uint\":1}},\"expect_error\":\"InvalidDatabase\"}}", .{});
}

fn recoveryCutDuringCreation(w: *Io.Writer) !void {
    var s = try begin(w, "A file cut off while it was being created, at every length up to a new database's size, in both versions. Creating writes the database header, then a root header of zeros, then the trailer of the empty root, and only then the committed size, so what a crash leaves is a prefix of that with no committed size. Since 92a926e such a file, if it's no bigger than a new database, is created again when it's opened: as version 2, even when the cut file was version 1, with the file ID and hash ID given to Database.init, which reopen passes here, and with a hash ID of zeros when it's given none. The cut file's own are lost. Shorter than the database header, it raises EndOfStream. Bigger than a new database, it's a full copy that didn't finish, which opens as a database without a first commit and is left as it is. new_with_hash_id and new_without_hash_id are what a database created again has to be, byte for byte. The port does what the original does here (D31 item 4).");
    try s.op("{{\"op\":\"create_database\",\"name\":\"new_with_hash_id\",\"file_id\":\"00000000000000c2\"}}", .{});
    try s.op("{{\"op\":\"create_database\",\"name\":\"new_without_hash_id\",\"file_id\":\"00000000000000c2\",\"hash_id\":null}}", .{});

    // one byte bigger than a new database, which isn't created again
    try s.op("{{\"op\":\"close\"}}", .{});
    try s.op("{{\"op\":\"raw_write\",\"offset\":24,\"bytes\":{{\"hex\":\"0000000000000000\"}},\"note\":\"the committed size, which creating writes last\"}}", .{});
    try s.op("{{\"op\":\"raw_append\",\"bytes\":\"x\"}}", .{});
    try s.op("{{\"op\":\"reopen\",\"file_id\":\"00000000000000c2\",\"hash_id\":\"sha1\",\"note\":\"58 bytes: bigger than a new database, so it's left for the next sync\"}}", .{});
    try withoutFirstCommit(&s);
    try s.op("{{\"op\":\"close\"}}", .{});

    // version 2, from the whole of it back. each cut is of the database the last reopen
    // created, with its committed size not written yet
    var length: u64 = 57;
    while (length >= 1) : (length -= 1) {
        if (length >= 19 and length != 57) try s.op("{{\"op\":\"close\"}}", .{});
        if (length >= 20) try s.op("{{\"op\":\"raw_write\",\"offset\":24,\"bytes\":{{\"hex\":\"0000000000000000\"}}}}", .{});
        try s.op("{{\"op\":\"raw_truncate\",\"length\":{d}}}", .{length});
        try reopenCut(&s, length, 2);
    }

    // version 1, each cut from inputs/v1-new
    length = 62;
    while (length >= 1) : (length -= 1) {
        try s.op("{{\"op\":\"raw_load\",\"input\":\"v1-new\"}}", .{});
        try s.op("{{\"op\":\"raw_write\",\"offset\":29,\"bytes\":{{\"hex\":\"0000000000000000\"}}}}", .{});
        try s.op("{{\"op\":\"raw_truncate\",\"length\":{d}}}", .{length});
        try reopenCut(&s, length, 1);
        if (length >= 20) try s.op("{{\"op\":\"close\"}}", .{});
    }

    // and version 1 files without a first commit that are bigger than a new one
    try s.op("{{\"op\":\"raw_load\",\"input\":\"v1-history\"}}", .{});
    try s.op("{{\"op\":\"raw_write\",\"offset\":29,\"bytes\":{{\"hex\":\"0000000000000000\"}}}}", .{});
    try s.op("{{\"op\":\"reopen\",\"note\":\"a version 1 history whose committed size is gone, which is left as it is\"}}", .{});
    try withoutFirstCommit(&s);
    try s.op("{{\"op\":\"close\"}}", .{});
    try s.op("{{\"op\":\"raw_load\",\"input\":\"v1-new\"}}", .{});
    try s.op("{{\"op\":\"raw_write\",\"offset\":29,\"bytes\":{{\"hex\":\"0000000000000000\"}}}}", .{});
    try s.op("{{\"op\":\"raw_append\",\"bytes\":\"x\"}}", .{});
    try s.op("{{\"op\":\"reopen\",\"file_id\":\"00000000000000c2\",\"hash_id\":\"sha1\",\"note\":\"63 bytes: one bigger than a new version 1 database, so it's left too\"}}", .{});
    try withoutFirstCommit(&s);
    try end(w);
}

fn recoveryCutDuringCreationReadOnly(w: *Io.Writer) !void {
    var s = try begin(w, "The cuts of recovery-cut-during-creation, opened read-only. Database.init cuts such a file to nothing to create it again, and since 2b8a980 a read-only file that can't be cut says so: the open raises NonResizable, the database stays closed, and the file stays as it was. Until then the cut was silently not done, and the file opened as a database without a first commit. Shorter than the database header, it raises EndOfStream first. One byte bigger than a new database it isn't cut, so it opens read-only as a database without a first commit, whose committed size raises InvalidDatabase and whose replica state is zero and zero. Each cut is of the last, as nothing changes the file in between.");
    try s.op("{{\"op\":\"close\"}}", .{});
    try s.op("{{\"op\":\"raw_write\",\"offset\":24,\"bytes\":{{\"hex\":\"0000000000000000\"}},\"note\":\"the committed size, which creating writes last\"}}", .{});
    try biggerReadOnly(&s, 58);
    var length: u64 = 57;
    while (length >= 1) : (length -= 1) {
        try cutReadOnly(&s, length);
    }
    try s.op("{{\"op\":\"raw_load\",\"input\":\"v1-new\"}}", .{});
    try s.op("{{\"op\":\"raw_write\",\"offset\":29,\"bytes\":{{\"hex\":\"0000000000000000\"}}}}", .{});
    try biggerReadOnly(&s, 63);
    length = 62;
    while (length >= 1) : (length -= 1) {
        try cutReadOnly(&s, length);
    }
    try end(w);
}

/// one byte past a new database of the file's version, which opening doesn't cut
fn biggerReadOnly(s: *S, length: u64) !void {
    try s.op("{{\"op\":\"raw_append\",\"bytes\":\"x\"}}", .{});
    try s.op("{{\"op\":\"reopen\",\"read_only\":true,\"note\":\"{d} bytes: bigger than a new database, so it isn't cut\"}}", .{length});
    try s.op("{{\"op\":\"committed_size\",\"expect_error\":\"InvalidDatabase\"}}", .{});
    try s.op("{{\"op\":\"replica_state\",\"as\":\"state\"}}", .{});
    try s.op("{{\"op\":\"close\"}}", .{});
}

fn cutReadOnly(s: *S, length: u64) !void {
    try s.op("{{\"op\":\"raw_truncate\",\"length\":{d}}}", .{length});
    const err = if (length < 20) "EndOfStream" else "NonResizable";
    try s.op("{{\"op\":\"reopen\",\"read_only\":true,\"expect_error\":\"{s}\",\"note\":\"{d} bytes\"}}", .{ err, length });
}

const SCRIPTS = [_]Script{
    .{ .name = "deep-tries", .write = deepTries },
    .{ .name = "deep-linked", .write = deepLinked },
    .{ .name = "deep-sorted", .write = deepSorted },
    .{ .name = "deep-sorted-existing", .write = deepSortedExisting },
    .{ .name = "iterator-tiers", .write = iteratorTiers },
    .{ .name = "iterator-tiers-linked", .write = iteratorTiersLinked },
    .{ .name = "iterator-tiers-sorted", .write = iteratorTiersSorted },
    .{ .name = "compact-partial-blocks", .write = compactPartialBlocks },
    .{ .name = "compact-full-blocks", .write = compactFullBlocks },
    .{ .name = "compact-sorted-separators", .write = compactSortedSeparators },
    .{ .name = "compact-sorted-history", .write = compactSortedHistory },
    .{ .name = "compact-sorted-removed-separators", .write = compactSortedRemovedSeparators },
    .{ .name = "replicate-history", .write = replicateHistory },
    .{ .name = "replicate-roots", .write = replicateRoots },
    .{ .name = "recovery-cut-during-creation", .write = recoveryCutDuringCreation },
    .{ .name = "recovery-cut-during-creation-read-only", .write = recoveryCutDuringCreationReadOnly },
};

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const arena = init.arena.allocator();

    const args = try init.minimal.args.toSlice(arena);
    if (args.len != 2) {
        std.debug.print("usage: longscripts <folder>\n", .{});
        std.process.exit(2);
    }
    try Io.Dir.cwd().createDirPath(io, args[1]);

    for (SCRIPTS) |script| {
        const path = try std.fs.path.join(arena, &.{ args[1], try std.mem.concat(arena, u8, &.{ script.name, ".json" }) });
        const file = try Io.Dir.cwd().createFile(io, path, .{ .truncate = true });
        defer file.close(io);
        var buffer: [64 * 1024]u8 = undefined;
        var writer = file.writerStreaming(io, &buffer);
        try script.write(&writer.interface);
        try writer.interface.flush();
    }
}
