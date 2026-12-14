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

### Building a real Arch or Manjaro ISO

`TARGET_DISTRO` (set with `make customize`) picks `profiles/archlinux/` or `profiles/manjaro/`, and each builds a genuine system of that distro — an Arch host can build either one. `build.sh` handles the differences automatically:

- **Deprecated repos**: the build-time `pacman.conf` is stripped of `community`, `testing` and `staging` sections (Arch merged `community` into `extra` and removed it from mirrors on 2025-03-01). A stale `[community]` would otherwise fail with `community.db ... 404` on every mirror.
- **Manjaro uses its own repos, not the host's**: `profiles/manjaro/mirrorlist` points at `manjaro/stable/$repo/$arch`. `build.sh` redirects pacstrap to it and installs it into the rootfs, so an Arch build host still produces a system whose `pacman` uses **Manjaro** repos. The trust chain is built with `pacman-key --populate archlinux manjaro` (Manjaro packages need both keyrings).
- **Kernel naming**: Manjaro has no bare `linux` package; the profile uses `linux-meta`, and build.sh generates the mkinitcpio preset from the kernel actually installed (`vmlinuz-618-x86_64`, etc.).
- **archiso hook on Manjaro**: Manjaro stable does not ship `archiso` / `mkinitcpio-archiso`, which this builder needs to boot the Live ISO. Their generic mkinitcpio hook files are copied from the Arch build host into the rootfs (the host needs the `archiso` package from `make bootstrap`). The system packages remain 100% Manjaro.

> Manjaro's **official** ISO profiles (at `https://code.manjaro.org/profiles/iso-profiles`) use a different toolchain (`buildiso` + four squashfs layers + Calamares) and are not used here: this project keeps its single-layer self-built ISO and `make chroot` → `make iso` workflow for both distros.

### Customizing an already-built system

The root filesystem lives in `new_building_os/`. If the directory is missing, `make chroot` builds it from scratch first, then opens an interactive root shell (mounting `/dev`, `/run`, `/proc`, `/sys`, `/dev/pts`, auto-unmounted on exit). Afterwards `make iso` rebuilds the initramfs from the final rootfs, repacks squashfs and produces a new ISO; it does not rerun pacstrap or mods, so manual changes are preserved.

`make chroot` does **no** rebuild on exit, so after installing a desktop or changing config you must run `make iso`. That step works on any Linux host (only generic packing tools are needed; mkinitcpio runs inside the rootfs); only **creating** a new rootfs requires an Arch/Manjaro host. First-time flow: `make bootstrap` → `make customize` → `make`; daily iteration: `make chroot` → `make iso`.

### Automatic mirror speed test (per distro)

Mirror selection is automated and **distro-correct** — the build never benchmarks Manjaro repos with Arch's `reflector`:

1. **Before `pacstrap`** — `build.sh` probes the mirrorlist that the bootstrap config actually points at (Manjaro's `profiles/manjaro/mirrorlist`, Arch's host list) with `curl`, sorts by measured download time, and makes pacstrap download from the fastest mirror. This is distro-agnostic on purpose: an **Arch host building Manjaro benchmarks Manjaro mirrors**, not Arch's.
2. **Inside the chroot** — after pacstrap and before mods, the target's own tool writes the fast mirrorlist into the shipped system: `reflector` for Arch, `pacman-mirrors` for Manjaro. This is where the **region** you pick in `make customize` applies (`reflector --country <region>` / `pacman-mirrors -c <region>`; `all` = no filter).

Run `make customize` and pick **Mirror region** — `China` (default), `all`, `Asia`, or a custom country list (`China,Germany` style). It is saved as `MIRROR_REGION` in `args.sh` and used in step 2. Set `MIRROR_RANK=0` in `args.sh` to skip all benchmarking (keeps the profile/host mirrorlist).

Notes:

- **Reusing an existing rootfs** (log shows `Reusing existing rootfs`): pacstrap does not rerun, but the in-chroot step still refreshes the mirrorlist from `make customize`, so no manual copy is needed.
- **`make iso`**: downloads nothing (mkinitcpio runs inside the rootfs), so mirrors are irrelevant.
- The package cache `pacman-cache/` is unrelated to mirror choice and needs no changes.

## Console and SSH login

The base ISO ships with OpenSSH preinstalled and configured by `mods/02-ssh-mod` (applied during both `make` and `make chroot`). The `root` password is **`root`** by default:

- **Console**: at the `login:` prompt use `root` / `root`.
- **SSH**: `sshd.service` is enabled at boot and permits root password login. Once the Live system has an IP (wired DHCP is enabled in `mods/01-base-mod`), connect with `ssh root@<ip>`. Host keys are generated on first boot and change every boot.

Find the IP with `ip addr` on the console (or check your DHCP / VirtualBox NAT leases). Behind VirtualBox NAT, add a port-forward (host `127.0.0.1:2222` → guest `22`) and connect with `ssh -p 2222 root@127.0.0.1`; see [docs/vbox-ssh-workflow.zh-CN.md](docs/vbox-ssh-workflow.zh-CN.md).

> Security: the `root` / `root` default is for local/Live debugging only. Change it with `passwd root`, or disable password login, before any networked or public deployment.

## Notes

- `mkarchiso` is a one-shot tool that builds its own rootfs and cannot hand back a customizable chroot. To preserve the `make chroot` → `make iso` semantics shared with the sibling projects, `build.sh` drives the same building blocks directly (pacstrap, mkinitcpio, mksquashfs, xorriso) using the profile's configs.
- Local builds reuse downloads via `pacman-cache/` (bind-mounted into the chroot, with a temporary pacman.conf pointing `CacheDir` at it); `make clean` never deletes it. CI sets `CI=1` and deliberately uses a fresh host cache each run.
- Cross-host builds: only creating a NEW rootfs requires an Arch-family host (`pacstrap`). An existing `new_building_os/` can be customized (`make chroot`) and packed (`make iso`) on any Linux host: `make iso` needs only generic tools (`squashfs-tools`, `xorriso`, `dosfstools`, `mtools`; add `grub-efi-amd64-bin` on Ubuntu for the optional EFI payload). `mkinitcpio` runs inside the rootfs, not on the host. BIOS boot files are found across both Arch and Ubuntu syslinux layouts. Bring `new_building_os/` and `pacman-cache/` along, and ensure the previous chroot exited cleanly.
- Offline install-to-disk: both profiles preinstall `grub` + `efibootmgr` in the rootfs, so the final ISO can be installed to a disk without network access. `test/install-iso-to-disk.sh` uses the tools already in `airootfs.sfs` (no `pacman -Sy`); it strips the Live-only `archiso` hook, rebuilds initramfs and installs UEFI GRUB. The ISO's own `BOOTX64.EFI` is an archiso standalone image tailored to the Live media and cannot boot the installed disk directly.
- There is intentionally no `.gitignore`: do not commit `new_building_os/`, `work/`, `dist/` or `pacman-cache/`.
- See [docs/PITFALLS.zh-CN.md](docs/PITFALLS.zh-CN.md) before making changes, especially if you are an AI collaborator joining from another machine.
