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

### Common commands

Run on an Arch Linux or Manjaro host, as a normal user (sudo is used internally):

```bash
make            # default target current: check tools → pacstrap a new rootfs → apply mods → rebuild initramfs → pack squashfs + ISO
make bootstrap  # check non-root and Arch/Manjaro host, install missing dependencies (builds nothing)
make customize  # TUI: distro, name, human-readable name, version, ISO label, compression, Live languages → writes args.sh
make menuconfig # TUI: build options, currently only KEEP_DOWNLOADED_PKGS (reuse pacman cache) → writes args.sh
make chroot     # build rootfs if missing, otherwise reuse; apply mods, then open an interactive root shell (auto-unmount on exit); no ISO
make iso        # rebuild initramfs + squashfs and produce ISO + .sha256 from the existing rootfs; errors if no rootfs
make clean      # remove new_building_os/, work/, dist/ and leftover mounts; keeps pacman-cache/
make fix-perms  # restore executable bits and convert CRLF to Unix line endings; run automatically by every other target
```

The ISO and checksum land in `dist/`. Every target except `help` runs `fix-perms` first, so a repo cloned on Windows needs no manual CRLF handling.

### Customizing an already-built system

The root filesystem lives in `new_building_os/`. If the directory is missing, `make chroot` builds it from scratch first, then opens an interactive root shell (mounting `/dev`, `/run`, `/proc`, `/sys`, `/dev/pts`, auto-unmounted on exit). Afterwards `make iso` rebuilds the initramfs from the final rootfs, repacks squashfs and produces a new ISO; it does not rerun pacstrap or mods, so manual changes are preserved.

`make chroot` does **no** rebuild on exit, so after installing a desktop or changing config you must run `make iso`. That step works on any Linux host (only generic packing tools are needed; mkinitcpio runs inside the rootfs); only **creating** a new rootfs requires an Arch/Manjaro host. First-time flow: `make bootstrap` → `make customize` → `make`; daily iteration: `make chroot` → `make iso`.

### Choosing the fastest pacman mirror before building

When creating a **new** rootfs, `make` / `make chroot` have pacstrap copy the **host's** `/etc/pacman.d/mirrorlist` into the rootfs; profiles ship no mirrorlist of their own (`profiles/*/pacman.conf` is all `Include = /etc/pacman.d/mirrorlist`). So pick mirrors on the **Arch/Manjaro build host** using the official `reflector`, which benchmarks download rates and sorts by speed:

```bash
sudo pacman -S reflector                                         # install once
sudo cp /etc/pacman.d/mirrorlist /etc/pacman.d/mirrorlist.bak    # back up first
sudo reflector --country China --protocol https --latest 10 --download-timeout 5 --sort rate --save /etc/pacman.d/mirrorlist
sudo pacman -Syy
```

Options: `--country China` limits the benchmark to Chinese mirrors (drop it if you have a proxy or good international bandwidth); `--latest 10` keeps only mirrors synced in the last 10 hours to avoid stale ones; `--sort rate` orders by measured download speed (the key to "fastest"); `--download-timeout 5` stops slow mirrors from stalling the whole benchmark.

Two exceptions:

- **Reusing an existing rootfs** (log shows `Reusing existing rootfs`): pacstrap does not rerun, so the chroot keeps using the old mirrorlist. Overwrite it with the host's latest one before `make chroot`:

  ```bash
  sudo cp /etc/pacman.d/mirrorlist new_building_os/etc/pacman.d/mirrorlist
  ```

- **`make iso`**: downloads nothing (mkinitcpio runs inside the rootfs), so mirrors are irrelevant.

The package cache `pacman-cache/` is unrelated to mirror choice and needs no changes.

## Console login

The base ISO has an empty `root` password: at the `login:` prompt type `root` and press Enter. `mods/01-base-mod` configures PAM `nullok` so an empty password is accepted. Change this before any networked or public deployment.

## Notes

- `mkarchiso` is a one-shot tool that builds its own rootfs and cannot hand back a customizable chroot. To preserve the `make chroot` → `make iso` semantics shared with the sibling projects, `build.sh` drives the same building blocks directly (pacstrap, mkinitcpio, mksquashfs, xorriso) using the profile's configs.
- Local builds reuse downloads via `pacman-cache/` (bind-mounted into the chroot, with a temporary pacman.conf pointing `CacheDir` at it); `make clean` never deletes it. CI sets `CI=1` and deliberately uses a fresh host cache each run.
- Cross-host builds: only creating a NEW rootfs requires an Arch-family host (`pacstrap`). An existing `new_building_os/` can be customized (`make chroot`) and packed (`make iso`) on any Linux host: `make iso` needs only generic tools (`squashfs-tools`, `xorriso`, `dosfstools`, `mtools`; add `grub-efi-amd64-bin` on Ubuntu for the optional EFI payload). `mkinitcpio` runs inside the rootfs, not on the host. BIOS boot files are found across both Arch and Ubuntu syslinux layouts. Bring `new_building_os/` and `pacman-cache/` along, and ensure the previous chroot exited cleanly.
- Offline install-to-disk: both profiles preinstall `grub` + `efibootmgr` in the rootfs, so the final ISO can be installed to a disk without network access. `test/install-iso-to-disk.sh` uses the tools already in `airootfs.sfs` (no `pacman -Sy`); it strips the Live-only `archiso` hook, rebuilds initramfs and installs UEFI GRUB. The ISO's own `BOOTX64.EFI` is an archiso standalone image tailored to the Live media and cannot boot the installed disk directly.
- There is intentionally no `.gitignore`: do not commit `new_building_os/`, `work/`, `dist/` or `pacman-cache/`.
- See [docs/PITFALLS.zh-CN.md](docs/PITFALLS.zh-CN.md) before making changes, especially if you are an AI collaborator joining from another machine.
