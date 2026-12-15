# Porting notes — how each fix was derived

Target: Debian `nvidia-tesla-470` 470.256.02 (Kepler) on Linux 7.x, x86-64-v2.

## 1. Diagnosis order that actually worked

Read `make.log`, not the dpkg summary. The summary only says
`Bad return status for module build`. Three different failures wear the same coat:

| What you see in `make.log` | Real cause | Fix |
|---|---|---|
| `*** Failed CC version check. Bailing out! ***` after ~3 s, **zero** `error:` lines | clang mismatch (kernel built with a different clang than `PATH` resolves) | `scripts/dkms-build-env.conf` |
| `error: use of undeclared identifier …` | kernel API removed/renamed | port the code |
| `error: call to undeclared library function 'strncpy'` | `strncpy` deleted from the kernel in 7.2 | `strscpy` |

A useful bisect: count `grep -c "error:" make.log`. **0 errors + rc=2 means the build
never reached compilation** — it died in a pre-flight check.

## 2. Debian's patch set is applied at build time

`grep` the source tree for a symbol and find nothing, yet the compiler sees it. The
Debian package keeps54 patches under `patches/` and applies them from `dkms.conf`:

```
PATCH=(cc_version_check-gcc5.patch bashisms.patch 0001-… 0071-… 0074-… … 9003-…)
```

So the only way to fix that code is to **edit the patch file itself** — that is what
`patches/local/0001-…` does. Nothing in `Makefile`/`Kbuild` mentions `patches/`, which
is why a plain grep of the tree comes up empty.

`0071-backport-nv_vma_start_write-changes-from-570.169.patch` adds an open-coded VMA
writer lock to `nvidia/nv-mmap.c` because the kernel only exports
`__vma_start_write` as `EXPORT_SYMBOL_GPL` and the module says
`MODULE_LICENSE("NVIDIA")`. Kernel 7.0 replaced `VMA_LOCK_OFFSET` with
`VM_REFCNT_EXCLUDE_READERS_FLAG` and changed `__is_vma_write_locked()` from two
arguments to one.

## 3. Why the fallback cannot simply be bypassed

Kernel 7.3 still ships `vma_start_write()` — as a `static inline` in `mmap_lock.h` that
calls `__vma_start_write(vma, TASK_UNINTERRUPTIBLE)`. Calling it from a proprietary
module makes modpost resolve a GPL-only symbol, so the link fails. `vm_flags_set()` has
the same problem: it is an inline that calls `vma_start_write()`.

That leaves porting the fallback as the only option. Everything it needs still exists in
7.3 and needs no exported symbol:

```
VM_REFCNT_EXCLUDE_READERS_FLAG   mm_types.h   (1U << 30, fits the existing NvU32)
__vma_raw_mm_seqnum(vma)         mmap_lock.h  static inline, returns unsigned int
__is_vma_write_locked(vma)       mmap_lock.h  static inline, 1 argument now
vma->vm_refcnt / vm_lock_seq / vmlock_dep_map / vma_writer_wait   struct fields
refcount_* , rwsem_acquire , prepare_to_rcuwait , schedule         normal exports/inlines
```

The old code got the sequence number as an out-parameter of
`__is_vma_write_locked(vma, &seq)`; the new one has no out-parameter, so the sequence is
read directly with `__vma_raw_mm_seqnum(vma)` *before* the check — same semantics, both
require the mmap write lock that the caller already holds.

## 4. DRM atomic rename: two files, one trap

Kernel 7.2 renamed `struct drm_atomic_state` → `struct drm_atomic_commit` along with
`drm_atomic_state_{alloc,init,clear,put,default_*}`. Upstream's
`nvidia-470xx-fix-linux-7.2-part2.patch` adds the *forward* mapping (`new name → old
name`) to `nvidia-drm-priv.h`, which makes new-style source compile on old kernels — but
Debian's source still uses the old names, so kernel ≥ 7.2 needs the reverse mapping too.

`nvidia-drm-helper.c` includes `nvidia-drm-helper.h` and **never** `nvidia-drm-priv.h`,
so it needs its own copy of the block. Dropping it into a shared header instead would
work too, but duplicating the guard keeps the patch local and reviewable.

There is **no** `drm_atomic_commit_free()` in 7.3 — only the `__drm_atomic_commit_free`
kref callback — so `drm_atomic_state_free` maps to `drm_atomic_commit_put()`, which is
what the upstream comment says both were for ("use `drm_atomic_state_free()` if
`drm_atomic_state_put()` is not available").

## 5. One missing include, two errors

`nvidia-470xx-fix-linux-7.2-part3.patch` adds a `LINUX_VERSION_CODE` guard around a
`strncpy()` call in `nvidia-modeset-linux.c` but does not include `<linux/version.h>`.
Without it both `LINUX_VERSION_CODE` and `KERNEL_VERSION` evaluate to 0 under
`-Werror,-Wundef`, the guard takes the `#else` branch, and the removed `strncpy()` is
called. Adding the include fixes both errors at once.

## 6. Compiler selection must be per-kernel

xanmod kernels on this box are not built with the same clang:

```
grep CONFIG_CC_VERSION_TEXT /usr/src/linux-headers-<ver>/include/config/auto.conf
6.18.68-x64v2-xanmod1 -> Debian clang version 19.1.7 (3)
7.3.9-x64v2-xanmod1    -> Debian clang version 21.1.8 (3~bpo13+2)
```

DKMS 3.x sees `CONFIG_CC_IS_CLANG=y`, appends `LLVM=1`, and resolves `clang` from
`PATH` — so `CC=<compiler>` and the NVIDIA `MAKE[]` line are both overridden.
`$kernelver` *is* set when `build_environment` runs, which is enough to select the right
toolchain and avoid `IGNORE_CC_MISMATCH=1` (mixing compilers on a kernel module is how
you get bugs that only show up under load).

This also explains why a build can succeed when run by hand and then fail inside
`apt install`'s postinst: the postinst does not carry `IGNORE_CC_MISMATCH`, so any
workaround that depends on the environment dies there and leaves the package `iF`.

## 7. broadcom-sta

Five `strncpy()` call sites in `src/**/*.c`. Headers keep conditional compat macros
(`#define strncpy(d,s,n) osl_strncpy(...)`) that are not expanded on 7.x — the test
counts `.c` files only for that reason. `osl_strncpy()` returns `char *` while `strscpy`
returns `ssize_t`, so the body becomes `strscpy(d, s, n); return d;`.

## 8. Header-only kernel trees blind conftest (learned the hard way on 7.4-rc7)

`scripts/install-kernel-headers.sh` runs `make modules_prepare`, which is enough to
*compile* an out-of-tree module — but it produces **no `Module.symvers`**. Two separate
things then go wrong:

1. NVIDIA's `module_symvers_sanity_check` aborts before compiling. Escape:
   `IGNORE_MISSING_MODULE_SYMVERS=1` (NVIDIA prints it in the error).
2. **The dangerous one:** conftest decides `NV_IS_EXPORT_SYMBOL_PRESENT_*` by grepping
   `Module.symvers`. With no file every probe answers "not present", so the `#else`
   branch is taken even where the symbol exists. Two concrete failures seen:

   | Site | Branch taken | Why it breaks |
   |---|---|---|
   | `nv-timer.h` `nv_timer_delete_sync()` | `del_timer_sync()` | removed outright in 7.4 |
   | `nv-caps.c` `nv_cap_free_fd()` | `sys_close()` | not declared, implicit-decl error |

   Some wrong branches still *compile* and merely misbehave at runtime — that is worse
   than a build error, and it is why `0003` (version fallback) is a stopgap, not the fix.

**The real fix is to build `vmlinux` once** so `Module.symvers` exists, then rebuild the
module. Do this whenever you intend to boot the kernel, not only to compile against it.

Symptom signature: `grep -c "error:" make.log` is small (or zero) while the build fails —
pre-flight checks and implicit-declaration errors do not look like normal compile errors.
