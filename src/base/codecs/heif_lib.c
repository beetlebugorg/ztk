/*
 * The decoder of HEIF (HEIC) of a build with -Dheif: libheif and libde265,
 * compiled from their pinned source and linked statically (build.zig,
 * docs/references/dependencies.md). Both have the license LGPL-3.0; the
 * owner of ztk allowed them as an opt-in on 2026-11-29, off by default.
 *
 * ztk_heif_decode reads the primary image of the file in memory and gives
 * it as RGBA, 8 bits for each channel, rows from the top, in memory of
 * malloc that the caller frees with ztk_image_free (decode.c). libheif
 * applies the transforms of the file (irot, imir, and clap), and the size
 * of the handle is the size after them, so the limit on the pixels holds
 * before the decode. The security limits of libheif stay at their
 * defaults.
 *
 * Copyright (c) 2026 Jeremy Collins
 * SPDX-License-Identifier: BSD-2-Clause
 */
#include <stdlib.h>
#include <string.h>

#include <libheif/heif.h>

int ztk_heif_decode(const unsigned char *data, size_t len, unsigned long max_pixels, unsigned char **out,
                    unsigned int *width, unsigned int *height) {
  int rc = 1;
  struct heif_context *ctx = heif_context_alloc();
  struct heif_image_handle *handle = NULL;
  struct heif_image *img = NULL;
  *out = NULL;
  if (!ctx) return 1;
  if (heif_context_read_from_memory_without_copy(ctx, data, len, NULL).code != heif_error_Ok) goto done;
  if (heif_context_get_primary_image_handle(ctx, &handle).code != heif_error_Ok) goto done;
  {
    int w = heif_image_handle_get_width(handle);
    int h = heif_image_handle_get_height(handle);
    if (w <= 0 || h <= 0 || w > 65535 || h > 65535) goto done;
    if ((unsigned long)w * (unsigned long)h > max_pixels) goto done;
  }
  if (heif_decode_image(handle, &img, heif_colorspace_RGB, heif_chroma_interleaved_RGBA, NULL).code != heif_error_Ok)
    goto done;
  {
    size_t stride = 0;
    const uint8_t *src = heif_image_get_plane_readonly2(img, heif_channel_interleaved, &stride);
    int w = heif_image_get_width(img, heif_channel_interleaved);
    int h = heif_image_get_height(img, heif_channel_interleaved);
    if (!src || w <= 0 || h <= 0 || (unsigned long)w * (unsigned long)h > max_pixels) goto done;
    size_t row = (size_t)w * 4;
    unsigned char *px = malloc(row * (size_t)h);
    if (!px) goto done;
    for (int y = 0; y < h; y++) memcpy(px + row * (size_t)y, src + stride * (size_t)y, row);
    *out = px;
    *width = (unsigned int)w;
    *height = (unsigned int)h;
    rc = 0;
  }
done:
  if (img) heif_image_release(img);
  if (handle) heif_image_handle_release(handle);
  heif_context_free(ctx);
  return rc;
}
