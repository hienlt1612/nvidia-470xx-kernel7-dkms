# nvidia-470xx-kernel7-dkms

DKMS patch set that keeps the **legacy NVIDIA tesla-470 driver (470.256.02, Kepler /
Quadro K5000)** building on **Linux kernel 7.x**, plus the matching **broadcom-sta (wl)**
fix. Debian's `nvidia-tesla-470` package builds fine on 6.18 and dies on 7.x in four
independent ways; this repo carries the missing fixes.

Status: **built and installed** for `7.3.9-x64v2-xanmod1` (compile + DKMS install
verified; boot/GPU-load not yet exercised on 7.x).

## Why it breaks

| # | Failure on 7.x | Where it comes from |
|---|---|---|
| 1 | `acpi_bus_register_driver` undeclared | kernel 7.3 ACPI API rename |
| 2 | `strncpy` implicit declaration | kernel **7.2 deleted `strncpy`** |
| 3 | `VMA_LOCK_OFFSET` undeclared, `__is_vma_write_locked` arity | Debian's **own** `patches/0071-…` backport, applied at build time |
| 4 | `drm_atomic_state*` → incomplete type / wrong arg type | kernel **7.2 renamed `drm_atomic_state` → `drm_atomic_commit`** |

Plus one toolchain trap: kernel 6.18 is built with **clang 19**, kernel 7.x with
**clang 21**, and NVIDIA's `cc_version_check` aborts in ~3 s with *zero* compile errors.

## Layout

```
patches/
  upstream/     vendored chain from joanbm/nvidia-470xx-linux-mainline (attribution in SOURCES.md)
  local/        this repo's fixes:
                  0001  rewrites Debian's patches/0071 VMA-lock backport for >= 7.0
                  0002  DRM atomic rename shim + #include <linux/version.h>
  broadcom-sta/ 0001  strncpy -> strscpy (5 call sites)
scripts/
  apply.sh            patch an NVIDIA DKMS source tree (also --dry-run / --revert)
  apply-broadcom.sh   patch a broadcom-sta source tree
  install.sh          end-to-end (root): clang selection -> patch -> dkms install
  dkms-build-env.conf per-kernel clang selection, install to /etc/dkms/
tests/            run_tests.sh + 4 test scripts
docs/             porting notes (the full reasoning behind each fix)
```

All patches apply with **`-p1`** and use relative `a/` `b/` labels.

## Install

```sh
sudo scripts/install.sh 7.3.9-x64v2-xanmod1 --broadcom
```

or step by step:

```sh
#1. compiler selection (must come first — the postinst build needs it)
sudo cp scripts/dkms-build-env.conf /etc/dkms/build-env.conf
sudo mkdir -p /etc/dkms/framework.conf.d
echo 'build_environment="/etc/dkms/build-env.conf"' | \
  sudo tee /etc/dkms/framework.conf.d/10-clang-select.conf

# 2. patch (dry-run first)
scripts/apply.sh /usr/src/nvidia-tesla-470-470.256.02 --dry-run
sudo scripts/apply.sh    /usr/src/nvidia-tesla-470-470.256.02
sudo scripts/apply-broadcom.sh /usr/src/broadcom-sta-6.30.223.271

# 3. build
sudo dkms install nvidia-tesla-470/470.256.02 -k 7.3.9-x64v2-xanmod1 --force
sudo dkms install broadcom-sta/6.30.223.271  -k 7.3.9-x64v2-xanmod1 --force

# 4. verify
dkms status | grep 7.3.9
modinfo -F vermagic /lib/modules/7.3.9-x64v2-xanmod1/updates/dkms/nvidia-tesla-470.ko
```

`GRUB_DEFAULT` is deliberately **not** touched — boot the new kernel manually
(Esc → Advanced options) and confirm `nvidia-smi` first.

## Tests

```sh
tests/run_tests.sh           # all
tests/run_tests.sh --quick   # skip the two tests that download a source package
```

| Test | What it proves |
|---|---|
| `test_patches_structure.sh` | files present, relative labels, no absolute paths, complete upstream chain |
| `test_build_env.sh` | clang selection picks clang 19 for 6.x and default clang for 7.x, incl. unknown versions |
| `test_apply.sh` | whole set applies to a **pristine** Debian source, content assertions, `--revert` works |
| `test_broadcom.sh` | 5 live `strncpy()` calls are gone and `osl_strncpy` still returns `char *` |

The two download tests fetch the official `.deb` into a temp dir and **skip** (exit 0)
when offline, so `run_tests.sh` stays green in a sandbox.

## Rollback

```sh
sudo scripts/apply.sh    /usr/src/nvidia-tesla-470-470.256.02 --revert
sudo scripts/apply-broadcom.sh /usr/src/broadcom-sta-6.30.223.271 --revert
sudo dkms install nvidia-tesla-470/470.256.02 -k <oldkernel> --force
sudo apt purge linux-image-<v> linux-headers-<v>   # kernel side
```

## Scope and honesty

- Compile + DKMS install verified on `7.3.9-x64v2-xanmod1`; **not yet booted**.
  A failed boot falls back to the previous kernel in the GRUB menu.
- `MODULE_LICENSE("NVIDIA")` is proprietary: the kernel's `vma_start_write()` pulls in
  `__vma_start_write` (`EXPORT_SYMBOL_GPL`), so modpost rejects it. That is why fix #3
  **ports** Debian's fallback instead of bypassing it.
- broadcom-sta is only needed for Broadcom Wi-Fi; this machine uses Intel `iwlwifi`,
  so its build failure is harmless — the fix is included anyway so `apt install
  linux-image-*` does not stop at a half-configured package.

## Credits

- Upstream patch chain: [joanbm/nvidia-470xx-linux-mainline](https://github.com/joanbm/nvidia-470xx-linux-mainline)
- Related: [Frogging-Family/nvidia-all](https://github.com/Frogging-Family/nvidia-all),
  [haxllo/nvidia-470xx-linux-7.0](https://github.com/haxllo/nvidia-470xx-linux-7.0)
- Debian packaging/patches: nvidia-tesla-470 (Andreas Beckmann, Debian NVIDIA maintainers)
