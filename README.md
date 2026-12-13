# arch-mini

> Language / 语言: English | [中文](docs/README.zh-CN.md)

arch-mini builds a small, bootable Arch-family Live ISO as a clean starting point for customization. It is intended for ordinary users who want to build their own Linux with as few commands as possible, then generate an installable ISO for batch deployment. It follows the same architecture as [fedora-Mini](https://github.com/mayloglog/fedora-Mini) and [Ubuntu-Mini](https://github.com/mayloglog/Ubuntu-Mini), built on Arch's native toolchain (pacstrap / mkinitcpio / archiso profiles).

The repository name is **arch-mini**, not manjaro-mini: `archiso` is the upstream tool for Arch, and profiles allow producing both Arch-native and Manjaro-derived ISOs. Profiles live under `profiles/<distro>/` and are selected with `TARGET_DISTRO`.

## Project structure

- `args.sh` — single source of truth for identity, distro, cache, compression and Live language settings.
- `shared.sh` — colors, `judge`, TUI palette and shared helpers.
- `makefile` — command semantics: `bootstrap`, `chroot`, `iso`, `clean`, `customize`, `menuconfig`.
- `build.sh` — stage orchestration for rootfs and ISO.
- `clean_all.sh` — removes build artifacts while keeping the package cache.
- `mods/` — numbered rootfs customization modules executed inside the chroot in order.
- `profiles/archlinux/`, `profiles/manjaro/` — archiso profiles: `profiledef.sh`, `packages.<arch>`, `pacman.conf`, `airootfs/`, `grub/`, `syslinux/`.
- `test/` — end-to-end test scripts.
- `.github/workflows/` — CI workflows.
- `docs/` — Chinese README and pitfalls/handover notes for AI collaborators.

## Quick start

Run on an Arch Linux or Manjaro host, as a normal user (sudo is used internally):

```bash
make bootstrap          # check OS and install host dependencies
make customize          # optional TUI: distro, name, version, compression, languages
make                    # full build: rootfs -> chroot mods -> ISO
```

Two-stage workflow for customization:

```bash
make chroot             # build rootfs if missing, apply mods, enter interactive chroot
# ... customize freely, then `exit`
make iso                # rebuild initramfs, squashfs and ISO from the current rootfs
```

Find the ISO and checksum under `dist/`. Boot it to verify, or open it with Cubic to keep customizing.

## Console login

The base ISO has an empty `root` password: at the `login:` prompt type `root` and press Enter. `mods/01-base-mod` configures PAM `nullok` so an empty password is accepted. Change this before any networked or public deployment.

## Notes

- `mkarchiso` is a one-shot tool that builds its own rootfs and cannot hand back a customizable chroot. To preserve the `make chroot` → `make iso` semantics shared with the sibling projects, `build.sh` drives the same building blocks directly (pacstrap, mkinitcpio, mksquashfs, xorriso) using the profile's configs.
- Local builds reuse downloads via `pacman-cache/` (bind-mounted into the chroot, with a temporary pacman.conf pointing `CacheDir` at it); `make clean` never deletes it. CI sets `CI=1` and deliberately uses a fresh host cache each run.
- Cross-host builds: only creating a NEW rootfs requires an Arch-family host (`pacstrap`). An existing `new_building_os/` can be customized (`make chroot`) and packed (`make iso`) on any Linux host: `make iso` needs only generic tools (`squashfs-tools`, `xorriso`, `dosfstools`, `mtools`; add `grub-efi-amd64-bin` on Ubuntu for the optional EFI payload). `mkinitcpio` runs inside the rootfs, not on the host. BIOS boot files are found across both Arch and Ubuntu syslinux layouts. Bring `new_building_os/` and `pacman-cache/` along, and ensure the previous chroot exited cleanly.
- Offline install-to-disk: both profiles preinstall `grub` + `efibootmgr` in the rootfs, so the final ISO can be installed to a disk without network access. `test/install-iso-to-disk.sh` uses the tools already in `airootfs.sfs` (no `pacman -Sy`); it strips the Live-only `archiso` hook, rebuilds initramfs and installs UEFI GRUB. The ISO's own `BOOTX64.EFI` is an archiso standalone image tailored to the Live media and cannot boot the installed disk directly.
- There is intentionally no `.gitignore`: do not commit `new_building_os/`, `work/`, `dist/` or `pacman-cache/`.
- See [docs/PITFALLS.zh-CN.md](docs/PITFALLS.zh-CN.md) before making changes, especially if you are an AI collaborator joining from another machine.
