// Deklarationen für die in macOS enthaltene libarchive (BSD-Lizenz).
#pragma once
#include <sys/types.h>
#include <stdint.h>
#include <time.h>
struct archive; struct archive_entry;
#define A struct archive *
#define E struct archive_entry *
A archive_read_new(void);
int archive_read_support_filter_all(A);
int archive_read_support_format_7zip(A); int archive_read_support_format_ar(A);
int archive_read_support_format_cab(A);  int archive_read_support_format_cpio(A);
int archive_read_support_format_iso9660(A); int archive_read_support_format_lha(A);
int archive_read_support_format_rar(A);  int archive_read_support_format_rar5(A);
int archive_read_support_format_tar(A);  int archive_read_support_format_xar(A);
int archive_read_support_format_zip(A);  int archive_read_support_format_raw(A);
int archive_read_add_passphrase(A, const char *);
int archive_read_open_filenames(A, const char **, size_t);
int archive_read_next_header(A, struct archive_entry **);
int archive_read_data_block(A, const void **, size_t *, int64_t *);
int archive_read_free(A);
A archive_write_new(void);
int archive_write_set_format_zip(A); int archive_write_set_format_7zip(A);
int archive_write_set_format_pax_restricted(A);
int archive_write_add_filter_gzip(A); int archive_write_add_filter_bzip2(A);
int archive_write_add_filter_xz(A);
int archive_write_set_options(A, const char *);
int archive_write_set_passphrase(A, const char *);
int archive_write_open_filename(A, const char *);
int archive_write_header(A, E);
ssize_t archive_write_data(A, const void *, size_t);
ssize_t archive_write_data_block(A, const void *, size_t, int64_t);
int archive_write_finish_entry(A); int archive_write_close(A); int archive_write_free(A);
A archive_write_disk_new(void); int archive_write_disk_set_options(A, int);
const char *archive_error_string(A);
int archive_format(A); int archive_filter_code(A, int); int64_t archive_filter_bytes(A, int);
const char *archive_format_name(A);
E archive_entry_new(void); void archive_entry_free(E);
const char *archive_entry_pathname(E); void archive_entry_set_pathname(E, const char *);
const char *archive_entry_symlink(E); void archive_entry_set_symlink(E, const char *);
const char *archive_entry_hardlink(E); void archive_entry_set_hardlink(E, const char *);
int64_t archive_entry_size(E); int archive_entry_size_is_set(E); void archive_entry_set_size(E, int64_t);
time_t archive_entry_mtime(E); int archive_entry_mtime_is_set(E); void archive_entry_set_mtime(E, time_t, long);
mode_t archive_entry_filetype(E); void archive_entry_set_filetype(E, unsigned int);
void archive_entry_set_perm(E, mode_t);
int archive_entry_is_encrypted(E);
#undef A
#undef E
unsigned long crc32(unsigned long, const unsigned char *, unsigned int);
