/* SPDX-License-Identifier: BSD-3-Clause */

/*
 * A write that needs a new level in an extent tree that is already at the
 * maximum depth.
 *
 * The file's extent tree (see the .sh) has depth 5, and its root and every
 * node hold one entry with eh_max 1, so adding an extent needs a sixth
 * level.  ext4_ext_insert_extent() grew the tree, then looked the block up
 * again; ext4_find_extent() refused the depth-6 tree, freed the path and
 * cleared it, and ext4_ext_insert_extent() went on to release the path it
 * still held (heap-use-after-free with AddressSanitizer).
 *
 * The write into the hole must allocate nothing (the free block count is
 * the same after a remount), and the file must keep its data.  ext4_fwrite()
 * returns EOK on this path with nothing written, because its exit path
 * returns the result of putting the inode reference back, so the test
 * checks the byte count.
 */

#include "test_util.h"

static uint64_t free_blocks(void)
{
	struct ext4_mount_stats st;

	TEST_ASSERT_EQ(EOK, ext4_mount_point_stats(TEST_MP, &st));
	return st.free_blocks_count;
}

int main(int argc, char **argv)
{
	const char *img = test_image_arg(argc, argv);
	ext4_file f;
	size_t cnt;
	uint64_t before;
	char c = 0;

	TEST_ASSERT_EQ(EOK, test_mount(img, false));
	before = free_blocks();
	TEST_ASSERT_EQ(EOK, ext4_fopen(&f, TEST_MP "f", "r+b"));
	TEST_ASSERT_EQ(EOK, ext4_fseek(&f, 100 * 4096, SEEK_SET));
	cnt = 1;
	ext4_fwrite(&f, "y", 1, &cnt);
	TEST_ASSERT_EQ(0, cnt);
	TEST_ASSERT_EQ(EOK, ext4_fclose(&f));
	test_umount();

	TEST_ASSERT_EQ(EOK, test_mount(img, true));
	TEST_ASSERT_EQ(before, free_blocks());
	TEST_ASSERT_EQ(EOK, ext4_fopen(&f, TEST_MP "f", "rb"));
	TEST_ASSERT_EQ(EOK, ext4_fread(&f, &c, 1, &cnt));
	TEST_ASSERT_EQ(1, cnt);
	TEST_ASSERT_EQ('x', c);
	TEST_ASSERT_EQ(EOK, ext4_fseek(&f, 100 * 4096, SEEK_SET));
	c = 0;
	TEST_ASSERT_EQ(EOK, ext4_fread(&f, &c, 1, &cnt));
	TEST_ASSERT_EQ(0, c);
	TEST_ASSERT_EQ(EOK, ext4_fclose(&f));
	test_umount();
	return 0;
}
