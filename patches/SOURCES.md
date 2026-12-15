# Patch provenance

## `patches/upstream/` — vendored, unmodified

Source: <https://github.com/joanbm/nvidia-470xx-linux-mainline> (Joan Bruguera Micó),
the same chain the AUR `nvidia-470xx-dkms` package uses.

| File in this repo | Upstream file | Purpose |
|---|---|---|
| `nvidia-470xx-fix-linux-7.0.patch` | same | `dma_fence_signal()` returns `void`, conftest probes |
| `nvidia-470xx-fix-linux-7.2-part1.patch` | same | DRM atomic conftest + `nvidia-drm` build glue |
| `nvidia-470xx-fix-linux-7.2-part2.patch` | same | `drm_atomic_state` → `drm_atomic_commit` rename shim (conftest + `priv.h`) |
| `nvidia-470xx-fix-linux-7.2-part3.patch` | same | `strncpy` removal (kernel 7.2) in `os-interface.c` and friends |
| `nvidia-470xx-fix-linux-7.3.patch` | same | `acpi_bus_register_driver` removal (kernel 7.3) in `nv-acpi.c` |
| `nvidia-470xx-fix-linux-7.4.patch` | same | `drm/plane: Remove reset` + `drm/crtc: Remove reset` (kernel 7.4) in `nvidia-drm-crtc.c` |

Fetched 2026-12-15 from `master`. Re-fetch and diff if you need a newer revision.

Related projects consulted (no code taken from them):
<https://github.com/Frogging-Family/nvidia-all> (has a `kernel-7.3-vma.patch`, but it
targets driver 570/575 and does not apply to 470),
<https://github.com/haxllo/nvidia-470xx-linux-7.0>,
<https://github.com/thepanzerguy04/nvidia-470xx-gentoo-patches> and
<https://github.com/Kerosene209/nvidia-470xx-gentoo-patches> (both mirrors of joanbm).

## `patches/local/` — written for this repo

Both patches were produced by diffing the Debian source tree before/after the fixes and
verified against a pristine `nvidia-tesla-470-kernel-dkms` package.

### `0001-fix-debian-0071-vma-lock-for-linux7.patch`

Rewrites **Debian's own** `patches/0071-backport-nv_vma_start_write-changes-from-570.169.patch`
(applied at build time through `dkms.conf`'s `PATCH=(…)` list — the code is *not* in the
source tree until the build runs).

- `VMA_LOCK_OFFSET` → `VM_REFCNT_EXCLUDE_READERS_FLAG` (`1U << 30`, still fits `NvU32`)
- `__is_vma_write_locked(vma, &mm_lock_seq)` →1-argument form, seq obtained from
  `__vma_raw_mm_seqnum(vma)` (static inline in `mmap_lock.h`)

Why not call the kernel's own `vma_start_write()`? Because it is a static inline that
references `__vma_start_write`, which is `EXPORT_SYMBOL_GPL`, and the module declares
`MODULE_LICENSE("NVIDIA")`. Modpost rejects that, so the fallback has to be ported.

### `0002-local-fixes-drm-modeset-linux7.patch`
- `nvidia-drm-priv.h`: add the `#else` (kernel >= 7.2) branch mapping the old
  `drm_atomic_state*` names onto `drm_atomic_commit*`. `drm_atomic_commit_free()` does not
  exist, so `drm_atomic_state_free` maps to `drm_atomic_commit_put()`.
- `nvidia-drm-helper.c`: the same shim, duplicated because this file includes only
  `nvidia-drm-helper.h` and never `nvidia-drm-priv.h`.
- `nvidia-modeset-linux.c`: add `#include <linux/version.h>`. Without it both
  `LINUX_VERSION_CODE` and `KERNEL_VERSION` evaluate to 0, the `#else` branch is taken and
  the removed `strncpy()` gets called — one missing include, two errors.

### `0003-timer-delete-symvers-fallback.patch` — **build-time only**

Cannot go through `apply.sh`: it patches text that Debian's `patches/0066-backport-nv_timer_delete_sync-*.patch`
*adds during the build*, so the target lines do not exist in the source tree. Register it with
`sudo scripts/apply-buildtime.sh`, which copies it into `<src>/patches/` and appends it to
`dkms.conf`'s `PATCH=(...)`.

Root cause is the same as the `nv-caps.c` `sys_close` failure: conftest decides
`NV_IS_EXPORT_SYMBOL_PRESENT_*` by grepping `Module.symvers`, and a header-only tree
(`make modules_prepare`) has none — so every symbol probe answers "not present" and the
`#else` branch is taken. On kernel >= 7.4 that branch calls `del_timer_sync()`, which no
longer exists. The fix adds a version fallback (`>= 6.15` → `timer_delete_sync`) and the
missing `#include <linux/version.h>` in `common/inc/nv-timer.h`.

**Prefer a real `Module.symvers`** (build `vmlinux` once) over patching probes one by one:
a wrong probe can also pick a branch that compiles but misbehaves, and that fails silently.

## `patches/broadcom-sta/`

### `0001-strncpy-removed-in-linux-7.2.patch`

Written for this repo. `strncpy` was removed from the kernel in v7.2; replaces all five
call sites with `strscpy`, and makes `osl_strncpy()` return `d` because `strscpy` returns
`ssize_t`, not `char *`.

### `0002-linux7.4-api-updates.patch`

Written for this repo. Kernel 7.4 removed/changed three APIs `wl` still used:

| Site | Change |
|---|---|
| `wl_linux.c` (2 call sites) | `net_device_ops.ndo_do_ioctl` → `ndo_eth_ioctl` (identical signature) |
| `wl_cfg80211_hybrid.c` `add_key`/`get_key`/`del_key` | `bool pairwise` → `enum nl80211_key_type type` |
| `wl_linux.c` (2 `if` statements) | `-Werror=empty-body`: `WL_ERROR()` expands to nothing without `BCMDBG_ERR` |

The key handlers never read that argument, so only the signature moves — a new
`>= 7.4` branch was added to the prototype block and to each definition's versioned
signature chain; the shared body is untouched. Everything stays behind
`LINUX_VERSION_CODE` guards, so the same source still builds on 6.x and 7.3.
