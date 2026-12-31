# arch-mini

> Language / 语言: English | [中文](docs/README.zh-CN.md)

arch-mini builds a small, bootable Arch-family Live ISO as a clean starting point for free customization. It is aimed at ordinary users: the goal is to build your own Linux with as few commands as possible, and to generate an installable ISO for batch deployment. Its architecture follows [fedora-Mini](https://github.com/mayloglog/fedora-Mini) and [Ubuntu-Mini](https://github.com/mayloglog/Ubuntu-Mini), built on Arch's native toolchain (pacstrap / mkinitcpio / archiso profiles).

`archiso` is Arch's upstream tool; through profiles it can produce both Arch-native and Manjaro-derived ISOs. Profiles live under `profiles/<distro>/` and are selected with `TARGET_DISTRO`.

### Common commands

Run on an Arch Linux or Manjaro host, as a normal user (sudo is used internally):

```bash
make            # default target current: check tools → pacstrap a new rootfs → apply mods → rebuild initramfs → pack squashfs + ISO
make bootstrap  # check non-root and Arch/Manjaro host, install missing dependencies (builds nothing)
make cfg        # (= make customize) TUI: distro (manjaro asks for a branch), auto-install SSH (y/n), system name, human-readable name, version, ISO label, compression, mirror region, Live languages → writes args.sh
make menuconfig # TUI: build options, currently only KEEP_DOWNLOADED_PKGS (reuse pacman cache) → writes args.sh
make chroot     # build rootfs if missing, otherwise reuse; apply mods, then open an interactive root shell (auto-unmount on exit); no ISO
make iso        # rebuild initramfs + squashfs and produce ISO + .sha256 from the existing rootfs; errors if no rootfs
make clean      # remove new_building_os/, work/, dist/ and leftover mounts; keeps pacman-cache/
make fix-perms  # restore executable bits and convert CRLF to Unix line endings; run automatically by every other target
```

The artifacts land in `dist/`: the ISO and its matching `.sha256` checksum. Every target except `help` runs `fix-perms` first, so a repo cloned on Windows needs no manual CRLF handling. By default (`make customize` → auto-install SSH = **y**) the ISO comes with OpenSSH preinstalled and configured and the `root` password set to **root**; choosing **n** leaves a console-only system with an empty `root` password. See [Console and SSH login](#console-and-ssh-login).

### Customizing an already-built system

The recommended workflow is: `make cfg` to set your system parameters → `make chroot` to generate a minimal chroot base from those parameters → inside the chroot, install the desktop environment and packages you need and configure your own system and working environment → exit the chroot, then use `make iso` to pack everything into an ISO.

Because the official Arch/Manjaro installer requires you to write its configuration yourself, this project bundles a ready-to-use installer: during the `make chroot` stage, manually copy the `calamares/` folder into the chroot and run `install.sh` to add an **Install Linux** installer to the ISO (a single menu entry). See [docs/calamares-installer.zh-CN.md](docs/calamares-installer.zh-CN.md); for the design research see [docs/calamares-research.zh-CN.md](docs/calamares-research.zh-CN.md).

First build: `make bootstrap` → `make customize` → `make`; daily iteration: `make chroot` → `make iso`.

`make chroot` does **no** rebuild on exit, so after installing a desktop or changing config you must run `make iso`. `make iso` works on any Linux host (only generic packing tools are needed; mkinitcpio runs inside the rootfs); only **creating** a new rootfs requires an Arch/Manjaro host.

The root filesystem lives in `new_building_os/`. If the directory is missing, `make chroot` builds it from scratch first, then opens an interactive root shell (mounting `/dev`, `/run`, `/proc`, `/sys`, `/dev/pts`, auto-unmounted on exit). Once done, `make iso` rebuilds the initramfs from the final rootfs, repacks squashfs and produces the ISO; it does not rerun pacstrap or mods, so manual changes are preserved.

### Customizing an ISO with Cubic-Omni (GUI)

If you prefer a graphical workflow over `make chroot` → `make iso`, [Cubic-Omni](https://github.com/mayloglog/cubic-omni) can repackage arch-mini ISOs directly. It is a fork of Cubic (Custom Ubuntu ISO Creator) maintained by maylog that adds **Arch/Manjaro archiso** (and Fedora) support while keeping the original Debian behavior. It installs as `cubic-omni` alongside the original `cubic`, with its own command (`cubic-omni`), menu entry and config directory (`~/.config/cubic-omni/`).

Install the package for your host (`.pkg.tar.zst` for Arch/Manjaro, `.deb` for Debian/Ubuntu, `.rpm` for Fedora/RHEL — see the repository's GitHub Actions artifacts and its `docs/BUILD.md`), then:

1. Run `cubic-omni` and choose a project directory.
2. Select the **Arch / Manjaro** distribution family. It is chosen explicitly on the Project page, never guessed from the ISO file name.
3. Pick the ISO from `dist/` as the source image.
4. **Extract** — the archiso layout is detected automatically (`arch/x86_64/airootfs.sfs`, `arch/boot/x86_64/vmlinuz`, `initramfs.img`, `boot/<uuid>.uuid`).
5. **Customize** in the chroot terminal. The Packages page reads installed packages offline from `var/lib/pacman/local/*/desc`, so it works without `pacman` or network access; removals are applied with `pacman -R --noconfirm --nodeps` before repacking.
6. **Generate** — Cubic-Omni repacks the squashfs, recalculates `airootfs.sha512`, and if you changed the volume label, renames the `boot/<uuid>.uuid` marker and rewrites `archisosearchuuid=` in both GRUB and syslinux configs.

Notes:

- Generation needs a desktop GUI session. A headless SSH-only host can run detection but cannot finish producing the ISO.
- Kernel selection writes to archiso's fixed boot paths and never adds the Debian casper `boot=` parameter. After upgrading the kernel inside the chroot, switch the Kernel page source to the chroot kernel and regenerate.
- This is an alternative to this project's own `make chroot` → `make iso` flow, which remains the primary, script-driven path. Cubic-Omni can also open **Manjaro official** ISOs (four-layer squashfs): it merges the layers into one `rootfs.sfs` and recalculates `rootfs.md5`.

### Project structure

- `args.sh` — single source of truth for identity, distro, cache, compression, kernel parameters (`KERNEL_PARAMS` defaults to `cow_spacesize=4G`) and more.
- `shared.sh` — colors, `judge`, TUI palette and shared helpers.
- `makefile` — command semantics: `bootstrap`, `chroot`, `iso`, `clean`, `customize` (alias: `cfg`), `menuconfig`.
- `build.sh` — stage orchestration for rootfs and ISO.
- `clean_all.sh` — removes build artifacts while keeping the package cache.
- `mods/` — numbered rootfs customization modules executed inside the chroot in order.
- `profiles/archlinux/`, `profiles/manjaro/` — archiso profiles: `profiledef.sh`, `packages.<arch>`, `pacman.conf`, `airootfs/`, `grub/`, `syslinux/`.
- `test/` — end-to-end test scripts.
- `.github/workflows/` — CI workflows.
- `docs/` — Chinese README and pitfalls/handover notes for AI collaborators.

### Building a real Arch or Manjaro ISO

`TARGET_DISTRO` (set with `make customize`) picks `profiles/archlinux/` or `profiles/manjaro/`, and each builds a genuine system of that distro — an Arch host can build either one. `build.sh` handles the differences automatically:

- **Deprecated repos**: the build-time `pacman.conf` is stripped of `community`, `testing` and `staging` sections (Arch merged `community` into `extra` and removed it from mirrors on 2025-03-01). A stale `[community]` would otherwise fail with `community.db ... 404` on every mirror.
- **Manjaro uses its own repos, not the host's**: `profiles/manjaro/mirrorlist` points at `manjaro/stable/$repo/$arch`. `build.sh` redirects pacstrap to it and installs it into the rootfs, so an Arch build host still produces a system whose `pacman` uses **Manjaro** repos. The trust chain is built with `pacman-key --populate archlinux manjaro` (Manjaro packages need both keyrings).
- **Manjaro branch selection**: after choosing `manjaro` in `make customize`, a second menu asks for the repository branch — `stable` (default, tested), `testing` (newer, less tested), or `unstable` (synced with Arch daily). It is saved as `MANJARO_BRANCH` in `args.sh`; Arch Linux has no equivalent, so selecting `archlinux` skips this question entirely. The chosen branch drives the `/manjaro/<branch>/$repo/$arch` mirror paths for pacstrap and for the mirrorlist installed into the rootfs, and the in-chroot `pacman-mirrors` ranking pins it by rewriting the mirrorlist and `/etc/pacman-mirrors.conf` locally (no network, no `--set-branch`), so switching branch works even when reusing a rootfs.
- **archiso hook on Manjaro**: Manjaro stable does not ship `archiso` / `mkinitcpio-archiso`, which this builder needs to boot the Live ISO. Their generic mkinitcpio hook files are copied from the Arch build host into the rootfs (the host needs the `archiso` package from `make bootstrap`). The system packages remain 100% Manjaro.

> Manjaro's **official** ISO profiles (at `https://code.manjaro.org/profiles/iso-profiles`) use a different toolchain (`buildiso` + four squashfs layers + Calamares) and are not used here: this project keeps its single-layer self-built ISO and `make chroot` → `make iso` workflow for both distros.

### Automatic mirror speed test (per distro)

Mirror selection is automated and **distro-correct** — the build never benchmarks Manjaro repos with Arch's `reflector`:

1. **Before `pacstrap`** — `build.sh` probes the mirrorlist that the bootstrap config actually points at (Manjaro's `profiles/manjaro/mirrorlist`, Arch's host list) with `curl`, sorts by measured download time, and makes pacstrap download from the fastest mirror. This is distro-agnostic on purpose: an **Arch host building Manjaro benchmarks Manjaro mirrors**, not Arch's.
2. **Inside the chroot** — after pacstrap and before mods, the target's own tool writes the fast mirrorlist into the shipped system: `reflector` for Arch, `pacman-mirrors` for Manjaro. This is where the **region** you pick in `make customize` applies (`reflector --country <region>` / `pacman-mirrors --method rank --country <region>`; `all` = no filter).

Run `make customize` and pick **Mirror region** — `China` (default), `all`, `Asia`, or a custom country list (`China,Germany` style). It is saved as `MIRROR_REGION` in `args.sh` and used in step 2. Set `MIRROR_RANK=0` in `args.sh` to skip all benchmarking (keeps the profile/host mirrorlist).

A few notes:

- **Reusing an existing rootfs** (log shows `Reusing existing rootfs`): pacstrap does not rerun, but the in-chroot step still refreshes the mirrorlist from `make customize`, so no manual copy is needed.
- **`make iso`**: downloads nothing (mkinitcpio runs inside the rootfs), so mirrors are irrelevant.
- The package cache `pacman-cache/` is unrelated to mirror choice and needs no changes.

## Console and SSH login

The SSH setup and the `root` password are decided by the **Auto-install SSH** question in `make customize` (saved as `ENABLE_SSH` in `args.sh`, default **y**), applied by `mods/02-ssh-mod` during both `make` and `make chroot`:

| Choice          | `root` password | SSH                                                                                                                                |
| --------------- | --------------- | ---------------------------------------------------------------------------------------------------------------------------------- |
| **y** (default) | `root`          | `openssh` preinstalled, `sshd.service` enabled at boot, root password login allowed — reachable out of the box                     |
| **n**           | empty           | `openssh` left out, `sshd` not enabled/stopped — console-only, log in at `login:` with `root` and an empty password (PAM `nullok`) |

`make customize` also works when reusing a rootfs: switching between y and n is authoritative — `02-ssh-mod` undoes the previous mode (sets or clears the root password, enables or disables sshd), so `make iso` after a rebuild reflects the new choice.

**When SSH is on (y):** once the Live system has an IP (wired DHCP is enabled by `mods/01-base-mod`), connect with `ssh root@<ip>`. Find the IP with `ip addr` on the console (or check your DHCP / VirtualBox NAT leases). Behind VirtualBox NAT, add a port-forward (host `127.0.0.1:<host-port>` → guest `22`) and connect with `ssh -p <host-port> root@127.0.0.1`; see [docs/vbox-ssh-workflow.zh-CN.md](docs/vbox-ssh-workflow.zh-CN.md). Host keys are generated on first boot and change every boot.

> Security: the `root` / `root` default (y mode) and the empty-password root (n mode) are for local/Live debugging only. Set a password with `passwd root` and disable password login before any networked or public deployment.

## Notes

- `mkarchiso` is a one-shot tool that builds its own rootfs and cannot hand back a customizable chroot. To preserve the `make chroot` → `make iso` semantics shared with the sibling projects, `build.sh` drives the same building blocks directly (pacstrap, mkinitcpio, mksquashfs, xorriso) using the profile's configs.
- Local builds reuse downloads via `pacman-cache/` (bind-mounted into the chroot, with a temporary pacman.conf pointing `CacheDir` at it); `make clean` never deletes it. CI sets `CI=1` and deliberately uses a fresh host cache each run.
- Cross-host builds: only creating a NEW rootfs requires an Arch-family host (`pacstrap`). An existing `new_building_os/` can be customized (`make chroot`) and packed (`make iso`) on any Linux host: `make iso` needs only generic tools (`squashfs-tools`, `xorriso`, `dosfstools`, `mtools`; add `grub-efi-amd64-bin` on Ubuntu for the optional EFI payload). `mkinitcpio` runs inside the rootfs, not on the host. BIOS boot files are found across both Arch and Ubuntu syslinux layouts. Bring `new_building_os/` and `pacman-cache/` along, and ensure the previous chroot exited cleanly.
- Offline install-to-disk: both profiles preinstall `grub` + `efibootmgr` in the rootfs, so the final ISO can be installed to a disk without network access. `test/install-iso-to-disk.sh` uses the tools already in `airootfs.sfs` (no `pacman -Sy`); it strips the Live-only `archiso` hook, rebuilds initramfs and installs UEFI GRUB. The ISO's own `BOOTX64.EFI` is an archiso standalone image tailored to the Live media and cannot boot the installed disk directly.
- There is intentionally no `.gitignore`: do not commit `new_building_os/`, `work/`, `dist/` or `pacman-cache/`.
- Read [docs/PITFALLS.zh-CN.md](docs/PITFALLS.zh-CN.md) before making changes, especially if you are an AI collaborator joining from another machine.
- For temporarily installing a desktop and Chinese fonts in the Live ISO, or baking them into the ISO, see [docs/xfce-installation.zh-CN.md](docs/xfce-installation.zh-CN.md) (package names, disk space, missing `/usr/bin/X` and other pitfalls).
- To install Cinnamon and auto-login as `liveuser` at boot (matching the official Live CD), see [docs/cinnamon-installation.zh-CN.md](docs/cinnamon-installation.zh-CN.md).
- To style the LightDM login screen like Linux Mint (wallpaper background + translucent login card via `lightdm-slick-greeter`), see [docs/lightdm-mint-login.zh-CN.md](docs/lightdm-mint-login.zh-CN.md).
- To install KDE Plasma (SDDM + liveuser autologin), see [docs/kde-installation.zh-CN.md](docs/kde-installation.zh-CN.md).
- To install GNOME (GDM + liveuser autologin, Wayland/X11 pitfalls), see [docs/gnome-installation.zh-CN.md](docs/gnome-installation.zh-CN.md).
- To change ISO information after a desktop install (system name / version / label / compression / languages — which take effect via `make iso`, which need a rootfs rebuild, and which are ignored), see [docs/iso-recustomize.zh-CN.md](docs/iso-recustomize.zh-CN.md).
- To install the generated ISO to disk — unpacking the rootfs (keeping customization) vs. a fresh install with an installer, archinstall/Calamares usage, and why the Manjaro installer cannot be used directly — see [docs/install-your-iso.zh-CN.md](docs/install-your-iso.zh-CN.md).
- Calamares (GUI install) research: whether helper scripts are needed, a comparison of off-the-shelf solutions, and the adaptation differences between the two profiles, see [docs/calamares-research.zh-CN.md](docs/calamares-research.zh-CN.md).
- To package the Calamares GUI installer into the ISO (GUI partition / format / mount / user password + unpack squashfs + finishing script), including the full steps to install the installer into the rootfs and repack the ISO, see [docs/calamares-installer.zh-CN.md](docs/calamares-installer.zh-CN.md); the implementation is in the repo's `calamares/` directory.
- To debug a VirtualBox VM over SSH and sync the project from Windows, see [docs/vbox-ssh-workflow.zh-CN.md](docs/vbox-ssh-workflow.zh-CN.md) (openssh install, port forwarding, scp sync, and ownership/nesting pitfalls).
