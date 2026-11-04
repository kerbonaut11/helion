shell zig build install -Ddebug
shell zig build run -Ddebug &
target remote :1234
file zig-out/bin/kernel
