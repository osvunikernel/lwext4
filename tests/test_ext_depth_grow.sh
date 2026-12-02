# SPDX-License-Identifier: BSD-3-Clause
# 4 KiB blocks and one file, /f, 101 blocks long, whose first block holds
# "x".  Its extent tree is rewritten to depth 5, with the root and every
# index and leaf node holding one entry with eh_max 1, so the next extent
# added needs a new level, which would make the tree depth 6.
mkdir -p "$1.d"; printf 'x' > "$1.d/f"
lwext4_mke2fs -t ext4 -b 4096 -O ^has_journal,^metadata_csum -d "$1.d" "$1" 16M
PATH="$PATH:/sbin:/usr/sbin"
ino=$(debugfs -R 'stat f' "$1" 2>/dev/null | sed -n 's/^Inode: \([0-9]*\).*/\1/p')
data=$(debugfs -R 'bmap f 0' "$1" 2>/dev/null)
# Five free blocks for the five tree nodes, from the end of the 16 MiB image (the
# image holds one small file, so they are free; testb below fails the setup if not).
python3 - "$1" "$ino" "$data" <<'PY'
import struct, subprocess, sys
img, ino, data = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
BS = 4096
nodes = [4000, 4001, 4002, 4003, 4004]        # depth 4 .. 0 (node 4004 is the leaf)
def hdr(entries, mx, depth):
    return struct.pack('<HHHHI', 0xf30a, entries, mx, depth, 0)
def idx(lblk, pblk):
    return struct.pack('<IIHH', lblk, pblk & 0xffffffff, pblk >> 32, 0)
def ext(lblk, n, pblk):
    return struct.pack('<IHHI', lblk, n, pblk >> 32, pblk & 0xffffffff)
f = open(img, 'r+b')
for d, b in zip(range(4, -1, -1), nodes):
    blk = hdr(1, 1, d) + (idx(0, nodes[nodes.index(b) + 1]) if d else ext(0, 1, data))
    f.seek(b * BS); f.write(blk.ljust(BS, b'\0'))
root = hdr(1, 1, 5) + idx(0, nodes[0])
f.close()
cmds = ['sif <%d> block[%d] 0x%08x' % (ino, i, struct.unpack_from('<I', root.ljust(60, b'\0'), 4 * i)[0])
        for i in range(15)]
cmds += ['setb %d 5' % nodes[0], 'sif <%d> blocks 48' % ino, 'sif <%d> size %d' % (ino, 101 * BS)]
open(img + '.cmd', 'w').write('\n'.join(cmds) + '\n')
PY
for b in 4000 4001 4002 4003 4004; do
	debugfs -R "testb $b" "$1" 2>/dev/null | grep -q 'not in use' || { echo "block $b in use" >&2; exit 1; }
done
debugfs -w -f "$1.cmd" "$1" > /dev/null 2>&1
