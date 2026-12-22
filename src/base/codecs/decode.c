/*
 * The decoders of JPEG and WebP of ztk: libjpeg-turbo and libwebp, compiled
 * from source into each native build and linked statically (build.zig,
 * docs/references/dependencies.md).
 *
 * Each function decodes a whole file in memory into RGBA, 8 bits for each
 * channel, rows from the top, in memory of malloc that the caller frees
 * with ztk_image_free. libjpeg-turbo reports an error through its
 * error_exit, which may not return, so error_exit here goes back to the
 * call with longjmp: Zig has no setjmp. A limit on the pixels of an image
 * stops a file that asks for an image too large to allocate.
 *
 * Copyright (c) 2026 Jeremy Collins
 * SPDX-License-Identifier: BSD-2-Clause
 */
#include <setjmp.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "jpeglib.h"
#include "webp/decode.h"

struct ztk_err {
  struct jpeg_error_mgr pub;
  jmp_buf jump;
};

static void ztk_error_exit(j_common_ptr cinfo) {
  struct ztk_err *err = (struct ztk_err *)cinfo->err;
  longjmp(err->jump, 1);
}

/* The most scans of a JPEG. libjpeg-turbo reads each scan over all blocks
   of the image, and a scan can be a few bytes, so a small file with
   thousands of scans blocked the program for minutes. The progressive
   files of the common encoders have 10 to 20 scans. */
#define ZTK_MAX_SCANS 100

/* Called for each row of blocks of a file with more than one scan. */
static void ztk_progress(j_common_ptr cinfo) {
  if (cinfo->is_decompressor && ((j_decompress_ptr)cinfo)->input_scan_number > ZTK_MAX_SCANS)
    ztk_error_exit(cinfo);
}

/* No message of libjpeg-turbo goes to stderr. */
static void ztk_output_message(j_common_ptr cinfo) { (void)cinfo; }

static int too_large(unsigned long w, unsigned long h, unsigned long max_pixels) {
  return w == 0 || h == 0 || w > 65535 || h > 65535 || w * h > max_pixels;
}

/* Decodes the JPEG data. Gives 0 and the pixels, or -1. */
int ztk_jpeg_decode(const unsigned char *data, size_t len, unsigned long max_pixels,
                    unsigned char **out, unsigned *width, unsigned *height) {
  struct jpeg_decompress_struct cinfo;
  struct ztk_err err;
  struct jpeg_progress_mgr progress = {0};
  unsigned char *volatile pixels = NULL;
  *out = NULL;
  if (len == 0 || len > (size_t)0xffffffffu) return -1;
  cinfo.err = jpeg_std_error(&err.pub);
  err.pub.error_exit = ztk_error_exit;
  err.pub.output_message = ztk_output_message;
  if (setjmp(err.jump)) {
    jpeg_destroy_decompress(&cinfo);
    free(pixels);
    return -1;
  }
  jpeg_create_decompress(&cinfo);
  progress.progress_monitor = ztk_progress;
  cinfo.progress = &progress;
  jpeg_mem_src(&cinfo, data, (unsigned long)len);
  if (jpeg_read_header(&cinfo, TRUE) != JPEG_HEADER_OK) {
    jpeg_destroy_decompress(&cinfo);
    return -1;
  }
  if (too_large(cinfo.image_width, cinfo.image_height, max_pixels)) {
    jpeg_destroy_decompress(&cinfo);
    return -1;
  }
  cinfo.out_color_space = JCS_EXT_RGBA;
  jpeg_start_decompress(&cinfo);
  size_t stride = (size_t)cinfo.output_width * 4;
  pixels = malloc(stride * cinfo.output_height);
  if (pixels == NULL) {
    jpeg_destroy_decompress(&cinfo);
    return -1;
  }
  while (cinfo.output_scanline < cinfo.output_height) {
    JSAMPROW row = pixels + stride * cinfo.output_scanline;
    jpeg_read_scanlines(&cinfo, &row, 1);
  }
  jpeg_finish_decompress(&cinfo);
  *width = cinfo.output_width;
  *height = cinfo.output_height;
  jpeg_destroy_decompress(&cinfo);
  *out = pixels;
  return 0;
}

/* Decodes the WebP data: a still image, or the first frame of none. Gives 0
   and the pixels, or -1. */
int ztk_webp_decode(const unsigned char *data, size_t len, unsigned long max_pixels,
                    unsigned char **out, unsigned *width, unsigned *height) {
  int w = 0, h = 0;
  *out = NULL;
  if (!WebPGetInfo(data, len, &w, &h)) return -1;
  if (too_large((unsigned long)w, (unsigned long)h, max_pixels)) return -1;
  unsigned char *rgba = WebPDecodeRGBA(data, len, &w, &h);
  if (rgba == NULL) return -1;
  /* The buffer of libwebp has its own free: copy into memory of malloc. */
  size_t n = (size_t)w * (size_t)h * 4;
  unsigned char *pixels = malloc(n);
  if (pixels == NULL) {
    WebPFree(rgba);
    return -1;
  }
  memcpy(pixels, rgba, n);
  WebPFree(rgba);
  *width = (unsigned)w;
  *height = (unsigned)h;
  *out = pixels;
  return 0;
}

void ztk_image_free(unsigned char *pixels) { free(pixels); }
