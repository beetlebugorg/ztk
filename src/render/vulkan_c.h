/* The C header of the Vulkan renderer. The build translates this file
 * into the module `vulkan_c`. On Android it also has the surface of an
 * ANativeWindow (VK_KHR_android_surface).
 * Copyright (c) 2026 Jeremy Collins
 * SPDX-License-Identifier: BSD-2-Clause */
#if defined(__ANDROID__)
#define VK_USE_PLATFORM_ANDROID_KHR 1
#endif
#include <vulkan/vulkan.h>
