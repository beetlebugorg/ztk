/* A test library of the ELF loader: a local and a global thread-local
 * variable. tests/elf-tls.sh builds it. On AArch64 each access is a TLS
 * descriptor (R_AARCH64_TLSDESC, and R_X86_64_TLSDESC with
 * -mtls-dialect=gnu2).
 * Copyright (c) 2026 Jeremy Collins
 * SPDX-License-Identifier: BSD-2-Clause */
static __thread int counter = 5;
__thread long shared_value = 7;
int *counter_addr(void) { return &counter; }
long bump(void) { counter += 1; shared_value += 10; return counter * 1000 + shared_value; }

/* A function with no definition anywhere: the loader gives it a stub. */
extern int ztk_no_such_function(int);
int call_missing(int x) { return ztk_no_such_function(x); }

/* glibc gives __getauxval to libgcc. AT_PAGESZ is 6. */
extern unsigned long __getauxval(unsigned long);
unsigned long page_size(void) { return __getauxval(6); }
