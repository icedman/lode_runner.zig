const std = @import("std");

const movePolicy = .{
    .{ 0, 0, 0 }, //* move_map is used to find *//
    .{ 0, 1, 1 }, //* wheather to move a enm   *//
    .{ 1, 1, 1 }, //* by indexing into it with *//
    .{ 1, 2, 1 }, //* enm_byte + num_enm +     *//
    .{ 1, 2, 2 }, //* set_num to get a byte.   *//
    .{ 2, 2, 2 }, //* then that byte is checked*//
    .{ 2, 2, 3 }, //* for !=0 and then decrmnt *//
    .{ 2, 3, 3 }, //* for next test until = 0  *//
    .{ 3, 3, 3 },
    .{ 3, 3, 4 },
    .{ 3, 4, 4 },
    .{ 4, 4, 4 },
};

var moveOffset = 0;
var moveId = 0; //current guard id
