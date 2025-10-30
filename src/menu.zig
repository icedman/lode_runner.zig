const std = @import("std");

pub const MenuItem = struct {
    id: usize = 0,
    data: usize = 0,
    title: []const u8 = "",
    parent: ?*Menu = null,
    sub_menu: ?*Menu = null,
    clickable: bool = true,
};

pub const Menu = struct {
    parent: ?*Menu = null,
    items: [200]MenuItem = [_]MenuItem{.{}} ** 200,
    item_count: usize = 0,
    selected_idx: usize = 0,
};
