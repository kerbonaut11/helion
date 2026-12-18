cd zig
zig build -p stage3
cd ..
cp zig/stage3/bin/zig $1
