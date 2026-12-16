#!/bin/bash
# Two-stage Arch-family Live builder.
#   build.sh             full build: rootfs + iso
#   build.sh --chroot    build rootfs (if missing), apply mods, enter chroot
#   build.sh --iso       rebuild initramfs, squashfs and ISO from current rootfs
#
# We deliberately drive the archiso building blocks directly instead of calling
# mkarchiso: mkarchiso is a one-shot tool that creates its own work rootfs and
# cannot hand back a customizable chroot. This keeps the same command semantics
# as fedora-Mini / Ubuntu-Mini (make chroot -> customize -> make iso).

set -u
SCRIPT_DIR="$(dirname "$(readlink -f "$0")")"
cd "$SCRIPT_DIR" || exit 1
source ./args.sh
source ./shared.sh

STAGE="${1:-full}"
PKGS_FILE="$PROFILE_DIR/packages.$TARGET_ARCH"
PACMAN_CONF="$PROFILE_DIR/pacman.conf"
OVERLAY_DIR="$PROFILE_DIR/airootfs"
ISO_NAME="$TARGET_NAME-$TARGET_BUILD_VERSION-$BUILD_DATE-$TARGET_ARCH"
INSTALL_DIR="arch"
# Stable search UUID shared by the kernel cmdline (archisosearchuuid) and the
# /boot/<uuid>.uuid marker file. An ISO 9660 fs-uuid is derived from the volume
# timestamp, and libisofs/xorriso use SOURCE_DATE_EPOCH for it when exported.
# Derive ISO_UUID from that SAME epoch in UTC (exactly like official mkarchiso),
# otherwise the kernel's archisosearchuuid will not match the ISO's real
# /dev/disk/by-uuid/<...> and the archiso hook falls into the rescue shell.
[[ -v SOURCE_DATE_EPOCH ]] || printf -v SOURCE_DATE_EPOCH '%(%s)T' -1
export SOURCE_DATE_EPOCH
if [[ -z ${ISO_UUID:-} ]]; then
    TZ=UTC printf -v ISO_UUID '%(%F-%H-%M-%S-00)T' "$SOURCE_DATE_EPOCH"
fi
export ISO_UUID

#---------------------------------------------------------------------------
# helpers
#---------------------------------------------------------------------------
need_sudo() {
    if [[ $(id -u) -eq 0 ]]; then
        SUDO=""
    else
        SUDO="sudo"
        command -v sudo >/dev/null || { print_error "sudo is required"; exit 1; }
    fi
}

# Strip repositories that upstream removed from all mirrors. Arch merged
# [community] into [extra] in 2023 and deleted the old repo metadata on
# 2025-03-01; a stale [community] section makes `pacstrap -Sy` fail on every
# mirror with "community.db ... 404". The profile pacman.conf is cleaned at
# build time so this is automatic for BOTH distros and survives profile edits.
# Applied only to the temp build config; the strict profile config is restored
# into the rootfs afterwards.
sanitize_pacman_conf() {
    local src="$1" dst="$2"
    awk '
      /^[[:space:]]*\[/ {
        # A new section starts. Decide whether to drop everything until the
        # next section header, based on the section name on this line.
        drop = ($0 ~ /^[[:space:]]*\[(community|community-testing|testing|testing-debug|staging|staging-debug)\][[:space:]]*$/)
      }
      !drop { print }
    ' "$src" > "$dst"
}

is_manjaro() { [[ "$TARGET_DISTRO" == "manjaro" ]]; }

# Return the path to a Manjaro mirrorlist rewritten for the selected branch.
# Manjaro lays repos out as /manjaro/<branch>/$repo/$arch; the profile ships a
# stable list, so for testing/unstable we derive a branch-specific copy in
# $WORK_DIR. For stable (the default) the original profile file is returned.
# This feeds both pacstrap (via make_bootstrap_conf) and the installed rootfs.
manjaro_mirrorlist_path() {
    local src="$PROFILE_DIR/mirrorlist"
    local branch="${MANJARO_BRANCH:-stable}"
    [[ -f "$src" ]] || { print_error "Missing Manjaro mirrorlist: $src"; exit 1; }
    if [[ "$branch" == "stable" ]]; then
        printf '%s' "$src"
        return 0
    fi
    mkdir -p "$WORK_DIR"
    local out="$WORK_DIR/mirrorlist-manjaro-$branch"
    # Match the branch segment wherever it appears in the URL path: most
    # mirrors use /manjaro/<branch>/ but the official one uses /<branch>/.
    sed -e "s#/\(stable-staging\|stable\|testing\|unstable\)/#/$branch/#g" \
        -e "s|Manjaro stable mirrorlist|Manjaro $branch mirrorlist|g" \
        "$src" > "$out"
    printf '%s' "$out"
}

# Force the branch of every mirrorlist inside the built rootfs to
# MANJARO_BRANCH. Called from apply_mods so it ALSO fixes a reused rootfs and
# overrides whatever branch pacman-mirrors wrote during in-chroot ranking.
# Idempotent for stable. No-op for Arch (which has no branch concept).
sync_manjaro_branch() {
    is_manjaro || return 0
    local branch="${MANJARO_BRANCH:-stable}"
    local ml="$BUILD_ROOT/etc/pacman.d/mirrorlist"
    if [[ -f "$ml" ]]; then
        $SUDO sed -i -E "s#/(stable-staging|stable|testing|unstable)/#/$branch/#g" "$ml" 2>/dev/null || true
    fi
    # Keep pacman-mirrors' own config in sync so future in-guest generations
    # (and the shipped system) stay on the same branch.
    local pmc="$BUILD_ROOT/etc/pacman-mirrors.conf"
    if [[ -f "$pmc" ]]; then
        $SUDO sed -i -E "s#^[[:space:]]*Branch[[:space:]]*=.*#Branch = $branch#" "$pmc" 2>/dev/null || true
    fi
    print_info "Manjaro branch set to '$branch' in rootfs mirrorlist"
}

# Build the pacstrap-time pacman.conf. For Manjaro the profile ships its own
# mirrorlist (profiles/manjaro/mirrorlist) pointing at manjaro/stable/$repo/$arch;
# we rewrite every "Include = /etc/pacman.d/mirrorlist" to that absolute path so
# pacstrap pulls Manjaro packages even on an Arch host. The stock Arch profile
# keeps using the host mirrorlist. Signature checks are relaxed here because the
# target keyring does not exist yet; the strict profile conf is restored later.
# $1 = sanitized source conf, $2 = output conf for pacstrap.
make_bootstrap_conf() {
    local src="$1" dst="$2"
    if is_manjaro; then
        local mirror
        mirror="$(manjaro_mirrorlist_path)"
        [[ -f "$mirror" ]] || { print_error "Missing Manjaro mirrorlist: $mirror"; exit 1; }
        # Signature checks MUST be fully off for this bootstrap. pacstrap runs
        # pacman as the HOST, so it verifies with the host's /etc/pacman.d/gnupg
        # (Arch keys only) -- Manjaro's signers (Mark Wagie, Philip Mueller,
        # Manjaro Build Server) are "unknown trust" there. `PackageOptional`
        # is NOT enough: a cached .sig that fails verification still rejects
        # the package ("invalid or corrupted package (PGP signature)").
        # Only `Never` skips verification. This is safe: it applies to the
        # bootstrap conf ONLY; the strict profile conf is restored into the
        # rootfs right after, and setup_manjaro_keyring() then populates both
        # keyrings so the shipped system verifies normally.
        sed -e "s|^[[:space:]]*Include[[:space:]]*=[[:space:]]*/etc/pacman.d/mirrorlist|Include = $mirror|" \
            -e "s|^[[:space:]]*SigLevel[[:space:]]*=.*|SigLevel = Never|" \
            "$src" > "$dst"
    else
        cp "$src" "$dst"
    fi
}

# Benchmark the mirrorlist BEFORE pacstrap so the build itself downloads from
# the fastest mirror. Deliberately distro-agnostic: it curls whatever list the
# bootstrap conf points at, so an Arch host building Manjaro benchmarks MANJARO
# mirrors. We never call reflector here -- reflector would emit Arch repo paths
# and break the Manjaro bootstrap. Region is applied later, inside the chroot,
# by reflector / pacman-mirrors for the shipped ISO.
rank_mirrorlist_for_pacstrap() {
    local conf="$1"
    if [[ "${MIRROR_RANK:-1}" != "1" ]]; then
        print_info "Pre-pacstrap mirror ranking skipped (MIRROR_RANK=0)"
        return 0
    fi
    if ! command -v curl >/dev/null; then
        print_warn "curl not found; skipping pre-pacstrap mirror ranking"
        return 0
    fi

    local mirrorlist
    mirrorlist="$(awk -F= '/^[[:space:]]*Include[[:space:]]*=/ {
        v=$2; gsub(/[[:space:]]/, "", v); print v; exit
    }' "$conf")"
    if [[ -z "$mirrorlist" || ! -f "$mirrorlist" ]]; then
        print_warn "Cannot resolve mirrorlist from $conf; skipping ranking"
        return 0
    fi

    local tmp_times="$WORK_DIR/mirror-times.tsv"
    local ranked="$WORK_DIR/mirrorlist-fast"
    : > "$tmp_times"

    local n=0 url probe t
    while IFS= read -r url; do
        [[ -n "$url" ]] || continue
        n=$((n + 1))
        probe="${url//\$repo/core}"
        probe="${probe//\$arch/$TARGET_ARCH}"
        # Small range of core.db: enough to reflect download speed without
        # pulling the whole database. Failures are parked at 9999 so they sort
        # last (or get dropped entirely if nothing responds).
        if t="$(curl -fsS -o /dev/null -m 6 --connect-timeout 3 -r 0-262143 \
                 -w '%{time_total}' "$probe/core.db" 2>/dev/null)"; then
            printf '%s\t%s\n' "$t" "$url" >> "$tmp_times"
        else
            printf '9999\t%s\n' "$url" >> "$tmp_times"
        fi
    done < <(awk -F= '/^[[:space:]]*Server[[:space:]]*=/ {
        v=$2; sub(/^[[:space:]]+/, "", v); sub(/[[:space:]]+$/, "", v); print v
    }' "$mirrorlist")

    if (( n == 0 )); then
        print_warn "No Server entries in $mirrorlist; skipping ranking"
        return 0
    fi

    local ok
    ok="$(awk -F'\t' '$1 < 9999 {c++} END {print c+0}' "$tmp_times")"
    if (( ok == 0 )); then
        print_warn "All $n mirror probe(s) failed; keeping original mirrorlist"
        return 0
    fi

    sort -n -t$'\t' -k1,1 "$tmp_times" \
        | awk -F'\t' '$1 < 9999 {print "Server = " $2}' > "$ranked"

    # Repoint every Include that referenced the old mirrorlist at the ranked
    # copy. pacstrap copies this conf into the target, but build_rootfs()
    # restores the strict profile conf there right afterwards, so the host-only
    # ranked path never leaks into the shipped system.
    local tmpconf="$WORK_DIR/pacman-ranked.conf"
    awk -v old="$mirrorlist" -v new="$ranked" '
      /^[[:space:]]*Include[[:space:]]*=/ {
        split($0, a, "=")
        v = a[2]; gsub(/[[:space:]]/, "", v)
        if (v == old) { sub(/=.*/, "= " new); print; next }
      }
      { print }
    ' "$conf" > "$tmpconf"
    cp "$tmpconf" "$conf"
    print_ok "Pre-pacstrap mirror ranking ($TARGET_DISTRO, $ok/$n responded)"
}

# Populate the Manjaro trust chain inside the freshly bootstrapped rootfs.
# Manjaro packages are signed by keys in both archlinux-keyring and
# manjaro-keyring; the host keyring pacstrap copies over only covers Arch.
# Must run while the chroot filesystems are mounted.
setup_keyring() {
    # pacstrap copies the HOST keyring into the target, but its trustdb is not
    # usable inside a fresh rootfs (pacstrap even warns "no secret key
    # available to sign with"). Without rebuilding it, every in-guest
    # `pacman -S` during `make chroot` fails with "missing required signature",
    # so a standard Arch rootfs cannot install anything. Manjaro packages are
    # signed by keys in both keyrings; Arch only needs archlinux.
    local keys="archlinux"
    is_manjaro && keys="archlinux manjaro"
    mount_chroot_fs
    $SUDO chroot "$BUILD_ROOT" /bin/bash -lc "
        rm -rf /etc/pacman.d/gnupg
        pacman-key --init >/dev/null 2>&1
        pacman-key --populate $keys >/dev/null 2>&1
    " || { umount_chroot_fs; print_error "keyring setup failed"; exit 1; }
    umount_chroot_fs
    judge "Initialize keyring ($keys)"
}

# Write the archiso preset against the kernel actually installed in the rootfs.
# The overlay preset hardcodes /boot/vmlinuz-linux, which is wrong for Manjaro's
# version-named kernels (vmlinuz-618-x86_64 etc.). Keeping this in one function
# also lets `make iso` repair an old/reused rootfs before rebuilding initramfs.
write_archiso_preset() {
    local kver vmlinuz
    kver="$(ls -1 "$BUILD_ROOT/usr/lib/modules" 2>/dev/null | head -1)"
    [[ -n "$kver" ]] || { print_error "Cannot detect installed kernel modules in rootfs"; exit 1; }
    # Pick the kernel matching $kver. A plain `find | head -1` is ambiguous when
    # /boot holds more than one kernel (Manjaro names it vmlinuz-<kver>, Arch
    # vmlinuz-linux), and a mismatched kernel/initramfs pair breaks boot.
    vmlinuz="$BUILD_ROOT/boot/vmlinuz-$kver"
    [[ -f "$vmlinuz" ]] || vmlinuz="$BUILD_ROOT/boot/vmlinuz-linux"
    if [[ ! -f "$vmlinuz" ]]; then
        vmlinuz="$(find "$BUILD_ROOT/boot" -maxdepth 1 -type f -name 'vmlinuz*' | head -1)"
    fi
    [[ -n "$vmlinuz" ]] || { print_error "Cannot detect installed kernel for preset"; exit 1; }
    $SUDO mkdir -p "$BUILD_ROOT/etc/mkinitcpio.d"
    $SUDO tee "$BUILD_ROOT/etc/mkinitcpio.d/archiso.preset" >/dev/null <<EOF
# Generated by build.sh for the $TARGET_DISTRO profile (kernel $kver).
PRESETS=('default')
ALL_config='/etc/mkinitcpio.conf'
ALL_kver='${vmlinuz#"$BUILD_ROOT"}'
default_image='/boot/initramfs-linux.img'
default_options=''
EOF
}

# Manjaro stable does not ship archiso / mkinitcpio-archiso, but this builder's
# Live boot depends on the archiso mkinitcpio hook. Copy just those hook files
# from the Arch build host into the rootfs (they are generic initramfs scripts),
# so a pure-Manjaro package set can still boot the self-built ISO.
inject_archiso_hooks() {
    local host_hook_dir="/usr/lib/initcpio"
    [[ -d "$host_hook_dir/hooks" && -d "$host_hook_dir/install" ]] || {
        print_error "Arch host is missing $host_hook_dir (install package 'archiso' / 'mkinitcpio-archiso' via make bootstrap)"
        exit 1;
    }
    local f
    for f in hooks/archiso install/archiso hooks/archiso_shutdown install/archiso_shutdown; do
        [[ -f "$host_hook_dir/$f" ]] || continue
        $SUDO install -Dm644 "$host_hook_dir/$f" "$BUILD_ROOT/$host_hook_dir/$f"
    done
    write_archiso_preset
    judge "Inject archiso hooks + generate preset"
}

# Local builds reuse downloaded packages from ./pacman-cache. CI sets CI=1 and
# intentionally starts with a fresh cache on every runner, so it keeps the
# original host-cache behaviour.
use_local_cache() {
    [[ "${KEEP_DOWNLOADED_PKGS:-1}" == "1" && "${CI:-0}" != "1" ]]
}

# Project/profile files are host-independent and required on every stage.
check_config() {
    [[ -d "$PROFILE_DIR" ]] || { print_error "Missing profile: $PROFILE_DIR"; exit 1; }
    [[ -f "$PKGS_FILE" ]] || { print_error "Missing package list: $PKGS_FILE"; exit 1; }
    [[ -f "$PACMAN_CONF" ]] || { print_error "Missing pacman.conf: $PACMAN_CONF"; exit 1; }
    [[ -f "$PROFILE_DIR/profiledef.sh" ]] || { print_error "Missing profiledef.sh in $PROFILE_DIR"; exit 1; }
}

# Tool checks are split by stage so a rootfs built on one host can be packed
# on another. Only bootstrapping a NEW rootfs needs Arch-only tools; packing an
# ISO and entering an existing rootfs use generic cross-distro tools.
check_rootfs_tools() {
    # pacstrap's host keyring/mirrorlist defaults are Arch-specific.
    local tool
    for tool in pacstrap; do
        command -v "$tool" >/dev/null || {
            print_error "Missing tool: $tool (run make bootstrap)"
            print_error "Creating a new rootfs requires an Arch-family host (Arch Linux / Manjaro)."
            print_error "If a rootfs already exists on another host, copy new_building_os/"
            print_error "and pacman-cache/ here and run 'make chroot' to customize it."
            exit 1
        }
    done
}

# ISO packing tools are ordinary Linux packages available on any distro
# (squashfs-tools / xorriso / dosfstools / mtools). mkinitcpio is NOT needed on
# the host: build_initramfs() runs it inside the rootfs using that rootfs's own
# copy. grub-mkstandalone is optional (EFI payload is skipped if absent).
check_iso_tools() {
    local tool
    for tool in mksquashfs xorriso mkfs.fat mcopy; do
        command -v "$tool" >/dev/null || {
            print_error "Missing tool: $tool"
            print_error "Install it with your package manager (Arch: make bootstrap / make"
            print_error "bootstrap's DEPS; Ubuntu: squashfs-tools xorriso dosfstools mtools)."
            exit 1
        }
    done
}

# A previously built rootfs can be reused for cross-host customization.
rootfs_ready() {
    [[ -d "$BUILD_ROOT/usr/lib/modules" ]]
}

# Old local builds wrote CacheDir at the cache root, so interrupted downloads
# (.pkg.tar.zst and .sig) sit in pacman-cache/ instead of pacman-cache/pkg/.
# Run this BEFORE pacstrap so a retry reuses them instead of re-downloading.
migrate_legacy_cache() {
    mkdir -p "$PACMAN_CACHE_DIR/pkg"
    local f base n=0
    for f in "$PACMAN_CACHE_DIR"/*.pkg.tar* "$PACMAN_CACHE_DIR"/*.sig; do
        [[ -f "$f" ]] || continue
        base="$(basename "$f")"
        dst="$PACMAN_CACHE_DIR/pkg/$base"
        # Never unlink a source that is the same inode as its cached copy.
        local src_id dst_id
        src_id="$(stat -c '%d:%i' "$f" 2>/dev/null)"
        dst_id="$(stat -c '%d:%i' "$dst" 2>/dev/null)"
        if [[ -n "$src_id" && "$src_id" == "$dst_id" ]]; then
            continue
        fi
        if [[ -n "$dst_id" ]]; then
            rm -f "$f" 2>/dev/null && n=$((n + 1))
        else
            mv -n "$f" "$PACMAN_CACHE_DIR/pkg/" 2>/dev/null && n=$((n + 1))
        fi
    done
    (( n > 0 )) && print_ok "Migrated $n legacy cache file(s) into pacman-cache/pkg"
}

# Move archives downloaded into the rootfs by an earlier build or a manual
# chroot out to the persistent cache before the bind hides them. The copy is
# never duplicated: cp -n leaves an existing cached copy untouched, then the
# rootfs copy is removed. Net result: one copy on disk, in ./pacman-cache/pkg.
seed_pacman_cache() {
    migrate_legacy_cache
    local cached="$BUILD_ROOT/var/cache/pacman/pkg"
    [[ -d "$cached" ]] || return 0

    # CRITICAL: when the persistent cache is already bind-mounted here,
    # "$cached" IS "$PACMAN_CACHE_DIR/pkg" and this "move" would delete the
    # live cache. cp -n returns 0 even when it skips an existing file, so the
    # guard must come first. Both the mount check and the inode check are kept
    # (the latter also catches a same-inode directory via any other bind).
    if mountpoint -q "$BUILD_ROOT/var/cache/pacman" 2>/dev/null || \
       mountpoint -q "$cached" 2>/dev/null; then
        return 0
    fi
    local src_id dst_id
    src_id="$(stat -c '%d:%i' "$cached" 2>/dev/null)"
    dst_id="$(stat -c '%d:%i' "$PACMAN_CACHE_DIR/pkg" 2>/dev/null)"
    [[ -n "$src_id" && "$src_id" == "$dst_id" ]] && return 0

    local f base dst src_id_f dst_id_f n=0
    for f in "$cached"/*.pkg.tar*; do
        [[ -f "$f" ]] || continue
        base="$(basename "$f")"
        dst="$PACMAN_CACHE_DIR/pkg/$base"
        cp -n "$f" "$dst" 2>/dev/null || continue
        # Only drop the rootfs copy if the cached file is a DIFFERENT inode
        # (cp -n returning 0 does not mean it actually copied anything).
        src_id_f="$(stat -c '%d:%i' "$f" 2>/dev/null)"
        dst_id_f="$(stat -c '%d:%i' "$dst" 2>/dev/null)"
        if [[ -n "$src_id_f" && "$src_id_f" != "$dst_id_f" ]]; then
            $SUDO rm -f "$f" 2>/dev/null && n=$((n + 1))
        fi
    done
    (( n > 0 )) && print_ok "Moved $n cached package(s) out of rootfs into pacman-cache"
}

mount_chroot_fs() {
    mountpoint -q "$BUILD_ROOT/proc" || $SUDO mount -t proc proc "$BUILD_ROOT/proc"
    mountpoint -q "$BUILD_ROOT/sys" || $SUDO mount -t sysfs sys "$BUILD_ROOT/sys"
    mountpoint -q "$BUILD_ROOT/dev" || $SUDO mount -B /dev "$BUILD_ROOT/dev"
    mountpoint -q "$BUILD_ROOT/run" || $SUDO mount -B /run "$BUILD_ROOT/run"
    mountpoint -q "$BUILD_ROOT/dev/pts" || $SUDO mount -t devpts devpts "$BUILD_ROOT/dev/pts" 2>/dev/null || true
    # Local only: bind the whole cache root onto the chroot. Everything pacman
    # writes under /var/cache/pacman (its default CacheDir is pkg/) lands in
    # ./pacman-cache directly, so no post-build copy step is needed.
    if use_local_cache; then
        # Release a leftover bind from an older build that mounted only pkg/.
        if mountpoint -q "$BUILD_ROOT/var/cache/pacman/pkg" 2>/dev/null; then
            $SUDO umount -lf "$BUILD_ROOT/var/cache/pacman/pkg" 2>/dev/null || true
        fi
        seed_pacman_cache
        $SUDO mkdir -p "$PACMAN_CACHE_DIR/pkg" "$BUILD_ROOT/var/cache/pacman"
        mountpoint -q "$BUILD_ROOT/var/cache/pacman" || \
            $SUDO mount -B "$PACMAN_CACHE_DIR" "$BUILD_ROOT/var/cache/pacman"
    fi
    judge "Mount chroot filesystems"
}

umount_chroot_fs() {
    local mp
    # Unmount the cache bind before the rest; never delete the rootfs with it live.
    for mp in "$BUILD_ROOT/var/cache/pacman/pkg" \
              "$BUILD_ROOT/var/cache/pacman" \
              "$BUILD_ROOT/dev/pts" "$BUILD_ROOT/dev" "$BUILD_ROOT/run" \
              "$BUILD_ROOT/sys" "$BUILD_ROOT/proc" "$BUILD_ROOT/etc/resolv.conf"; do
        mountpoint -q "$mp" 2>/dev/null && $SUDO umount -lf "$mp" 2>/dev/null || true
    done
    print_ok "Unmount chroot filesystems"
}

# Rank pacman mirrors from INSIDE the rootfs so it matches the target distro:
#   archlinux -> reflector       writes Arch's   $repo/os/$arch
#   manjaro   -> pacman-mirrors  writes Manjaro's /manjaro/stable/$repo/$arch
# Never use reflector for Manjaro (it would replace the repos with Arch's).
# Runs from apply_mods, i.e. after pacstrap and before mods, so both mod-time
# installs and the shipped ISO inherit the fast mirrorlist. Failure is
# non-fatal: the profile mirrorlist already in place is kept.
rank_mirrors_in_chroot() {
    [[ "${MIRROR_RANK:-1}" == "1" ]] || { print_info "Mirror ranking skipped (MIRROR_RANK=0)"; return 0; }
    local region="${MIRROR_REGION:-China}" ranker="reflector"
    is_manjaro && ranker="pacman-mirrors"
    # pacman-mirrors regenerates the mirrorlist from its own config, whose
    # Branch defaults to stable. Pin it to the chosen branch BEFORE ranking so
    # an unstable/testing build does not silently fall back to stable paths.
    local branch="${MANJARO_BRANCH:-stable}"

    # A stale resolv.conf symlink from a previous export would leave the
    # chroot offline, so write a real file for the duration of the ranking.
    # cleanup_before_export() restores the stub symlink when packing the ISO.
    printf 'nameserver 223.5.5.5\nnameserver 8.8.8.8\n' | $SUDO tee "$BUILD_ROOT/etc/resolv.conf" >/dev/null

    local rank_dir="$BUILD_ROOT/root/mirror-rank"
    $SUDO mkdir -p "$rank_dir"
    local region_q branch_q
    printf -v region_q '%q' "$region"   # safe even if the custom region has quotes
    printf -v branch_q '%q' "$branch"
    {
        echo '#!/bin/bash'
        echo 'set -u'
        echo "REGION=$region_q"
        echo "RANKER=$ranker"
        echo "BRANCH=$branch_q"
        cat <<'EOS'
command -v "$RANKER" >/dev/null 2>&1 || {
    pacman -Sy --noconfirm --needed "$RANKER" >/dev/null 2>&1 || exit 1
}
if [ "$RANKER" = reflector ]; then
    args=(--protocol https --latest 10 --download-timeout 5 --fastest 5 --sort rate)
    if [ -n "$REGION" ] && [ "$REGION" != all ]; then
        args+=(--country "$REGION")
    fi
    reflector "${args[@]}" --save /etc/pacman.d/mirrorlist || exit 1
else
    # pacman-mirrors writes a Manjaro-form mirrorlist to the same path.
    # `--method rank` sorts by measured response time. Do NOT combine
    # `--fasttrack` with `--country`: they are mutually exclusive on current
    # pacman-mirrors ("argument -f/--fasttrack: not allowed with -c/--country")
    # and the conflict silently falls back to the un-ranked profile list.
    #
    # Pin the branch LOCALLY, never with `--api --set-branch`: the --api mode
    # reaches out to repo.manjaro.org and hangs indefinitely on restricted
    # networks (no timeout), even though sync_manjaro_branch() already rewrote
    # /etc/pacman-mirrors.conf and the mirrorlist paths locally.
    # pacman-mirrors --method rank itself probes repo.manjaro.org and can hang
    # too, so cap it with `timeout`; on failure/timeout the sed below still
    # fixes the branch on the profile mirrorlist already in place, non-fatal.
    if [ -z "$REGION" ] || [ "$REGION" = all ]; then
        timeout 90 pacman-mirrors --method rank >/dev/null 2>&1 || true
    else
        timeout 90 pacman-mirrors --method rank --country "$REGION" >/dev/null 2>&1 || true
    fi
    sed -i "s#/\(stable-staging\|stable\|testing\|unstable\)/#/$BRANCH/#g" /etc/pacman.d/mirrorlist
fi
EOS
    } | $SUDO tee "$rank_dir/run.sh" >/dev/null
    $SUDO chmod +x "$rank_dir/run.sh"

    mount_chroot_fs
    if $SUDO chroot "$BUILD_ROOT" /bin/bash /root/mirror-rank/run.sh; then
        judge "Rank mirrors in chroot ($ranker, region=$region)"
    else
        print_warn "Mirror ranking failed; keeping the profile mirrorlist"
    fi
    $SUDO rm -rf "$rank_dir"
    umount_chroot_fs
}

# Read profiledef.sh values without executing arbitrary helper code beyond
# the simple scalar assignments that file normally contains.
read_profiledef() {
    ISO_LABEL_PROFILE="$( . "$PROFILE_DIR/profiledef.sh"; printf '%s' "${iso_label:-ARCHISO}" )"
    ISO_PUBLISHER="$( . "$PROFILE_DIR/profiledef.sh"; printf '%s' "${iso_publisher:-arch-mini}" )"
    ISO_APPLICATION="$( . "$PROFILE_DIR/profiledef.sh"; printf '%s' "${iso_application:-Arch Linux Live base}" )"
    # Override only when the caller did not set one explicitly.
    if [[ -z ${ISO_LABEL+x} ]] || [[ "$ISO_LABEL" = "ARCH_MINI" ]]; then
        ISO_LABEL="$ISO_LABEL_PROFILE"
    fi
}

#---------------------------------------------------------------------------
# stage: rootfs
#---------------------------------------------------------------------------
build_rootfs() {
    print_info "Building rootfs from $PKGS_FILE ..."
    mkdir -p "$PACMAN_CACHE_DIR/pkg"
    $SUDO mkdir -p "$BUILD_ROOT"
    if use_local_cache; then
        migrate_legacy_cache
    fi

    # pacstrap has no -d flag. Default behaviour copies the host keyring and
    # mirrorlist into the target, which is what our pacman.conf's
    # Include=/etc/pacman.d/mirrorlist needs.
    #
    # The -c flag means "use the host package cache"; keeping it would bypass
    # our ./pacman-cache. For local builds, generate a temporary pacman.conf
    # with CacheDir pointed at the project cache so downloads are reused.
    # Keep it at .../pacman-cache/pkg so it matches the bind-mounted chroot
    # path (/var/cache/pacman/pkg) and the in-chroot pacman.conf.
    #
    # Relax package signature checks in this BUILD-ONLY config: a flaky mirror
    # timing out on one .sig must not roll back the whole transaction. The
    # final rootfs gets the profile's original strict config restored below.
    # CI (CI=1) keeps the original -c host-cache behaviour.
    # Always strip deprecated repo sections first (community/testing/staging),
    # whether or not the profile still lists them. This is the automatic fix
    # for "community.db ... 404" on current mirrors.
    mkdir -p "$WORK_DIR"
    local conf_clean="$WORK_DIR/pacman-clean.conf"
    local conf_bootstrap="$WORK_DIR/pacman-bootstrap.conf"
    sanitize_pacman_conf "$PACMAN_CONF" "$conf_clean"
    make_bootstrap_conf "$conf_clean" "$conf_bootstrap"
    # Rank the mirrorlist the bootstrap conf actually points at (Manjaro's
    # profile list or Arch's host list), so pacstrap downloads from the fastest
    # mirror of the RIGHT distro. Must run before the local-cache sed below.
    rank_mirrorlist_for_pacstrap "$conf_bootstrap"

    local conf_for_pacstrap="$conf_bootstrap"
    local -a pacstrap_opts=(-C "$conf_bootstrap")
    if use_local_cache; then
        conf_for_pacstrap="$WORK_DIR/pacman-local.conf"
        # Keep manjaro's bootstrap `SigLevel = Never` (host keyring cannot
        # verify Manjaro signers); for Arch, relax to PackageOptional as before
        # so a flaky mirror .sig cannot roll back the whole transaction.
        local bootstrap_siglevel="DatabaseOptional PackageOptional"
        if is_manjaro; then bootstrap_siglevel="Never"; fi
        sed -e "s|^[[:space:]]*CacheDir[[:space:]]*=.*|CacheDir = $PACMAN_CACHE_DIR/pkg|" \
            -e "s|^[[:space:]]*SigLevel[[:space:]]*=.*|SigLevel = $bootstrap_siglevel|" \
            "$conf_bootstrap" > "$conf_for_pacstrap"
        pacstrap_opts=(-C "$conf_for_pacstrap")
    else
        pacstrap_opts+=(-c)
    fi

    # Retry on network failures. Cached packages are reused, so each retry only
    # re-fetches what actually failed instead of the whole package set.
    local pkg_list
    # Strip both full-line and trailing comments: a line like
    # "openssh   # preinstalled ..." would otherwise pass the words after '#'
    # to pacstrap as package names (target not found). Also drop surrounding
    # whitespace so blank fragments never reach the package list.
    pkg_list="$(sed -E 's/[[:space:]]+#.*$//; s/#.*$//; s/^[[:space:]]+//; s/[[:space:]]+$//' "$PKGS_FILE" | grep -vE '^$')"
    # SSH is opt-in: when `make customize` chose "n", do not preinstall
    # openssh. The 02-ssh-mod will also skip its setup in-chroot (via ssh.conf),
    # leaving a console-only system with root's empty password intact.
    if [[ "${ENABLE_SSH:-1}" != "1" ]]; then
        pkg_list="$(printf '%s\n' "$pkg_list" | grep -vE '^openssh$')"
        print_info "SSH disabled: openssh removed from package list"
    fi
    # Force a clean database sync before pacstrap.
    #
    # pacstrap runs `pacman -Sy`, which REUSES an existing *.db when its mtime
    # looks fresh (HTTP 304 "not modified"). When a rootfs is reused across
    # builds -- the default for `make`, which never wipes new_building_os --
    # that leaves STALE metadata behind. Real failure this fixes (Manjaro):
    # an old extra.db lacked python-npyscreen, so pacman-mirrors could not be
    # resolved -> its `provides pacman-mirrorlist` vanished -> pacman failed ->
    # base/archlinux-keyring/manjaro-keyring all failed with the misleading
    # "unable to satisfy dependency". Deleting the db files (plus any db
    # cached in the project cache) forces pacstrap to refetch current
    # databases, i.e. the equivalent of `pacman -Syy`. A brand-new rootfs has
    # nothing to remove, so this is a no-op on clean builds.
    local dbdir="$BUILD_ROOT/var/lib/pacman/sync"
    if [[ -d "$dbdir" ]]; then
        find "$dbdir" -maxdepth 1 -type f \
            \( -name '*.db' -o -name '*.db.sig' -o -name '*.db.tar*' \) \
            -exec $SUDO rm -f {} + 2>/dev/null || true
        print_info "Cleared stale pacman databases (forcing fresh sync)"
    fi
    # The project cache may also hold db files from a prior run; a cached db
    # can be reused by pacman even after the sync dir is cleaned.
    find "$PACMAN_CACHE_DIR" -maxdepth 2 -type f \
        \( -name '*.db' -o -name '*.db.sig' \) -exec rm -f {} + 2>/dev/null || true

    local attempt=1
    local max_attempts="${PACSTRAP_RETRIES:-3}"
    while ! $SUDO pacstrap "${pacstrap_opts[@]}" "$BUILD_ROOT" $pkg_list; do
        if (( attempt >= max_attempts )); then
            print_error "pacstrap failed after $attempt attempt(s)"
            exit 1
        fi
        print_warn "pacstrap attempt $attempt failed (network?). Retrying, reusing cache..."
        attempt=$((attempt + 1))
        sleep 2
    done
    print_ok "Bootstrap rootfs with pacstrap"

    # pacstrap copies the -C config into the target's /etc/pacman.conf. Put the
    # profile's original strict config back so the shipped system verifies
    # signatures normally and keeps a portable CacheDir path.
    $SUDO cp -f "$PACMAN_CONF" "$BUILD_ROOT/etc/pacman.conf"

    # Overlay profile files. cp -a preserves ownership/modes, unlike mkarchiso's
    # airootfs copy (which forces 644/755 root:root).
    if [[ -d "$OVERLAY_DIR" ]]; then
        $SUDO cp -a "$OVERLAY_DIR/." "$BUILD_ROOT/"
        judge "Apply profile airootfs overlay"
    fi

    if is_manjaro; then
        # pacstrap copies the HOST mirrorlist into the target; on an Arch host
        # that would leave the shipped ISO pointing at Arch repos. Replace it
        # with the profile's Manjaro mirrorlist so in-guest pacman stays Manjaro.
        $SUDO install -Dm644 "$(manjaro_mirrorlist_path)" "$BUILD_ROOT/etc/pacman.d/mirrorlist"
        print_ok "Install Manjaro mirrorlist into rootfs (branch: ${MANJARO_BRANCH:-stable})"
        # Manjaro stable has no archiso/mkinitcpio-archiso package. Inject the
        # archiso mkinitcpio hooks from the Arch build host and regenerate the
        # preset against the installed (version-named) kernel.
        inject_archiso_hooks
    fi
    # Rebuild the in-guest trust chain for BOTH profiles. Arch was missing
    # this entirely, so a fresh standard rootfs could not run `pacman -S`.
    setup_keyring

    # Make sure the package cache inside the rootfs points at our host cache.
    $SUDO mkdir -p "$BUILD_ROOT/var/cache/pacman/pkg"

    # Network for in-chroot pacman.
    printf 'nameserver 223.5.5.5\nnameserver 8.8.8.8\n' | $SUDO tee "$BUILD_ROOT/etc/resolv.conf" >/dev/null
}

apply_mods() {
    # Rank mirrors with the target distro's own tool before any in-chroot
    # pacman call, so mod-time installs and the shipped ISO use a fast source
    # of the RIGHT distro (host being Arch must not benchmark Manjaro repos).
    rank_mirrors_in_chroot
    # Enforce the selected Manjaro branch even when ranking was skipped or a
    # reused rootfs still carries a different branch in its mirrorlist.
    sync_manjaro_branch
    [[ -f "$MODS_DIR/install_all_mods.sh" ]] || { print_warn "No mods dispatcher found"; return 0; }
    $SUDO mkdir -p "$BUILD_ROOT/root/mods"
    $SUDO cp -a "$MODS_DIR/." "$BUILD_ROOT/root/mods/"
    $SUDO chmod +x "$BUILD_ROOT/root/mods/install_all_mods.sh"
    # Pass host-selected options into the chroot; mods cannot see host
    # environment variables, so hand them small config files instead.
    printf '%s\n' "${LANGUAGES:-en_US.UTF-8}" | $SUDO tee "$BUILD_ROOT/root/mods/languages.conf" >/dev/null
    printf '%s\n' "${ENABLE_SSH:-1}" | $SUDO tee "$BUILD_ROOT/root/mods/ssh.conf" >/dev/null
    mount_chroot_fs
    $SUDO chroot "$BUILD_ROOT" /bin/bash /root/mods/install_all_mods.sh || {
        umount_chroot_fs
        print_error "mods failed inside chroot"; exit 1;
    }
    $SUDO rm -rf "$BUILD_ROOT/root/mods"
    umount_chroot_fs
    judge "Apply mods inside chroot"
}

enter_chroot() {
    mount_chroot_fs
    print_info "Entering chroot. Exit with 'exit' when done."
    $SUDO chroot "$BUILD_ROOT" /bin/bash || true
    umount_chroot_fs
}

#---------------------------------------------------------------------------
# stage: iso
#---------------------------------------------------------------------------
prepare_iso_dirs() {
    sudo rm -rf "$WORK_DIR"
    # Kernel/initramfs live under $INSTALL_DIR/boot/$ARCH (the path the
    # profile's grub/syslinux configs point at); airootfs.sfs is under
    # $INSTALL_DIR/$ARCH. The Eltorito EFI image stays in boot/$ARCH.
    mkdir -p "$WORK_DIR/iso-root/$INSTALL_DIR/$TARGET_ARCH" \
             "$WORK_DIR/iso-root/$INSTALL_DIR/boot/$TARGET_ARCH" \
             "$WORK_DIR/iso-root/boot/$TARGET_ARCH" \
             "$WORK_DIR/iso-root/EFI/BOOT"
}

# `archiso` is a BUSYBOX initramfs runtime hook: its run_hook() sets
# mount_handler="archiso_mount_handler", which mounts the ISO and the overlay
# onto /new_root. A systemd-based initramfs (HOOKS containing `systemd`) never
# runs runtime hooks, so /new_root is never prepared and boot dies in
# initrd-switch-root.service with "Failed to start Switch Root".
#
# Reused rootfs directories can carry an old/distro-default mkinitcpio.conf
# with `systemd` in HOOKS even though the profile is correct. Normalize it from
# the ACTIVE profile on every ISO build so this cannot leak into an artifact.
ensure_live_initramfs_config() {
    local src="$PROFILE_DIR/airootfs/etc/mkinitcpio.conf"
    local dst="$BUILD_ROOT/etc/mkinitcpio.conf"
    [[ -f "$src" ]] || { print_error "Missing Live initramfs config: $src"; exit 1; }

    local hooks_line
    hooks_line="$(grep -E '^[[:space:]]*HOOKS=' "$src" | tail -1 || true)"
    if [[ -z "$hooks_line" ]] || [[ "$hooks_line" == *systemd* ]] || \
       [[ "$hooks_line" != *udev* ]] || [[ "$hooks_line" != *archiso* ]]; then
        print_error "Invalid Live mkinitcpio HOOKS in $src"
        print_error "Expected: udev + archiso, no systemd (current: ${hooks_line:-<missing>})"
        exit 1
    fi

    $SUDO cp -f "$src" "$dst"
    $SUDO chmod 0644 "$dst"
    # The preset may also be stale (e.g. a rootfs built before Manjaro support).
    write_archiso_preset
    print_ok "Normalize Live initramfs config (udev + archiso, no systemd)"
}

build_initramfs() {
    # The archiso mkinitcpio preset lives in the overlay; regenerate so the
    # current rootfs (including mods) is baked into the Live initramfs.
    ensure_live_initramfs_config
    mount_chroot_fs
    $SUDO chroot "$BUILD_ROOT" /bin/bash -lc \
        'mkinitcpio -p archiso' || {
            umount_chroot_fs
            print_error "mkinitcpio failed"; exit 1;
        }
    umount_chroot_fs
    judge "Rebuild Live initramfs"
}

cleanup_before_export() {
    # Remove builder-only state that must not be shipped in the Live payload.
    $SUDO rm -rf "$BUILD_ROOT/root/mods" 2>/dev/null || true
    # Do NOT leave a dangling resolv.conf symlink: systemd-resolved writes
    # /run/systemd/resolve/stub-resolv.conf at boot, so point at it here.
    $SUDO ln -sfn /run/systemd/resolve/stub-resolv.conf "$BUILD_ROOT/etc/resolv.conf" 2>/dev/null || true
    print_ok "Clean builder-only files"
}

make_squashfs() {
    local sfs="$WORK_DIR/iso-root/$INSTALL_DIR/$TARGET_ARCH/airootfs.sfs"
    # -Xdict-size is not accepted by the supported compressors here (e.g. zstd);
    # keep only the portable -b option so xz/zstd/gzip/lzo all work.
    # Exclude the package cache from the Live image: it lives on the host in
    # ./pacman-cache and is bind-mounted in during customization only. Without
    # this exclusion a stale pkg/ left in the rootfs would be shipped inside
    # the squashfs (wasting space and duplicating packages on disk).
    $SUDO mksquashfs "$BUILD_ROOT" "$sfs" \
        -noappend -comp "$SQUASHFS_COMPRESSION" \
        -b 1M -e var/cache/pacman >/dev/null || {
            print_error "mksquashfs failed"; exit 1;
        }
    ( cd "$(dirname "$sfs")" && $SUDO sha512sum airootfs.sfs > airootfs.sha512 )
    judge "Pack rootfs into squashfs ($SQUASHFS_COMPRESSION)"
}

copy_kernel() {
    # Read the EXACT paths written by write_archiso_preset()/mkinitcpio.
    # Never use `find -name 'initramfs*img' | head -1` here: alongside the
    # freshly built /boot/initramfs-linux.img (busybox + archiso hooks), a
    # Manjaro rootfs also has the pacstrap-installed /boot/initramfs-<kver>.img
    # (systemd initrd). Lexical order puts the latter first, so head -1 packs a
    # systemd initramfs into the ISO and boot dies in initrd-switch-root.service
    # with "Failed to start Switch Root" even though mkinitcpio logs succeeded.
    local preset="$BUILD_ROOT/etc/mkinitcpio.d/archiso.preset"
    local vmlinuz_rel initrd_rel
    vmlinuz_rel="$(sed -n "s/^[[:space:]]*ALL_kver='\(.*\)'[[:space:]]*$/\1/p" "$preset" | tail -1)"
    initrd_rel="$(sed -n "s/^[[:space:]]*default_image='\(.*\)'[[:space:]]*$/\1/p" "$preset" | tail -1)"
    [[ -n "$vmlinuz_rel" && -n "$initrd_rel" ]] || {
        print_error "Cannot read kernel paths from $preset (run build_initramfs first)"
        exit 1
    }
    local vmlinuz="$BUILD_ROOT$vmlinuz_rel"
    local initrd="$BUILD_ROOT$initrd_rel"
    [[ -f "$vmlinuz" && -f "$initrd" ]] || {
        print_error "Kernel or initramfs referenced by preset missing: $vmlinuz_rel / $initrd_rel"
        exit 1
    }
    $SUDO cp "$vmlinuz" "$WORK_DIR/iso-root/$INSTALL_DIR/boot/$TARGET_ARCH/vmlinuz"
    $SUDO cp "$initrd" "$WORK_DIR/iso-root/$INSTALL_DIR/boot/$TARGET_ARCH/initramfs.img"
    print_ok "Copy kernel and initramfs from preset ($vmlinuz_rel, $initrd_rel)"
}

render_bootloader() {
    local tmpl root="$WORK_DIR/iso-root"
    local -A vars=(
        [%ARCHISO_LABEL%]="$ISO_LABEL"
        [%ARCHISO_UUID%]="$ISO_UUID"
        [%INSTALL_DIR%]="$INSTALL_DIR"
        [%ARCH%]="$TARGET_ARCH"
        [%KERNEL_PARAMS%]="$KERNEL_PARAMS"
    )
    # Use archiso's shipped releng configs as defaults; allow profile override.
    local src_grub="$PROFILE_DIR/grub/grub.cfg"
    local src_sys="$PROFILE_DIR/syslinux/syslinux.cfg"
    [[ -f "$src_grub" ]] || src_grub="/usr/share/archiso/configs/releng/grub/grub.cfg"
    [[ -f "$src_sys" ]] || src_sys="/usr/share/archiso/configs/releng/syslinux/syslinux.cfg"

    for tmpl in "$src_grub" "$src_sys"; do
        [[ -f "$tmpl" ]] || continue
        local out
        case "$tmpl" in
            *grub*) out="$root/boot/grub/grub.cfg" ;;
            *)      out="$root/syslinux/syslinux.cfg" ;;
        esac
        mkdir -p "$(dirname "$out")"
        cp "$tmpl" "$out"
        for k in "${!vars[@]}"; do
            sed -i "s|${k}|${vars[$k]}|g" "$out"
        done
    done
    judge "Render bootloader configs"
}

build_efi_binary() {
    # Follow archiso's two-stage EFI boot: the binary embeds a small stub cfg
    # that locates the ISO volume (search --file) and sets root, then loads the
    # real menu from /boot/grub/grub.cfg on ISO 9660. Embedding the menu cfg
    # directly leaves GRUB's root pointing at the EFI partition, so the kernel
    # (which lives on the ISO) is not found even with the right path.
    local root="$WORK_DIR/iso-root"
    local menu_cfg="$root/boot/grub/grub.cfg"
    [[ -f "$menu_cfg" ]] || return 0
    command -v grub-mkstandalone >/dev/null || { print_warn "grub-mkstandalone missing; skipping EFI payload"; return 0; }

    # Marker file on ISO 9660 for GRUB to search for. Use the SAME ISO_UUID
    # that render_bootloader() baked into archisosearchuuid= in the menu, so
    # GRUB's search and the kernel's archiso hook agree on one marker.
    local search_file="/boot/${ISO_UUID}.uuid"
    mkdir -p "$root/boot"
    : > "$root$search_file"

    # Embedded stub cfg (mirrors archiso's grub-embed.cfg).
    local embed_cfg="$WORK_DIR/grub-embed.cfg"
    cat > "$embed_cfg" <<EOF
if [ -z "\$ARCHISO_HINT" ]; then
    regexp --set=1:ARCHISO_HINT '^\\(([^)]+)\\)' "\$cmdpath"
fi
if search --no-floppy --set=archiso_device --file '$search_file' --hint "\$ARCHISO_HINT"; then
    export ARCHISO_HINT="\$archiso_device"
fi
if [ -n "\$ARCHISO_HINT" ] && [ -e "(\$ARCHISO_HINT)/boot/grub/grub.cfg" ]; then
    set root="\$ARCHISO_HINT"
    configfile "(\$ARCHISO_HINT)/boot/grub/grub.cfg"
else
    echo "Could not find the ISO volume for '$search_file'!"
fi
EOF
    $SUDO grub-mkstandalone -O x86_64-efi \
        -o "$root/EFI/BOOT/BOOTX64.EFI" \
        "boot/grub/grub.cfg=$embed_cfg" >/dev/null 2>&1 || {
            print_warn "grub-mkstandalone failed; BIOS boot still available"; return 0;
        }
    print_ok "Build EFI bootloader"
}

pack_iso() {
    local out="$DIST_DIR/$ISO_NAME.iso"
    mkdir -p "$DIST_DIR"
    local -a xorriso_opts=(
        -iso-level 3 -rock -joliet -joliet-long
        -V "$ISO_LABEL" -A "$ISO_APPLICATION" -publisher "$ISO_PUBLISHER"
        -b syslinux/isolinux.bin -c syslinux/boot.cat
        -no-emul-boot -boot-load-size 4 -boot-info-table
        -eltorito-alt-boot
        -e "boot/$TARGET_ARCH/efiboot.img" -no-emul-boot
        -isohybrid-gpt-basdat
        -o "$out" "$WORK_DIR/iso-root"
    )
    # Eltorito EFI image: a small FAT image holding the standalone bootloader.
    local efi_img="$WORK_DIR/iso-root/boot/$TARGET_ARCH/efiboot.img"
    if [[ -f "$WORK_DIR/iso-root/EFI/BOOT/BOOTX64.EFI" ]]; then
        mkdir -p "$WORK_DIR/efi-tmp/EFI/BOOT"
        cp "$WORK_DIR/iso-root/EFI/BOOT/BOOTX64.EFI" "$WORK_DIR/efi-tmp/EFI/BOOT/BOOTX64.EFI"
        # Follow archiso's _make_efibootimg(): size the FAT image from the
        # actual payload plus 8 MiB slack, and create it with mkfs.fat.
        # mformat on a fixed 8/16 MiB image still hit "Disk full" in CI when
        # the embedded BOOTX64.EFI grew; a fixed size is not reliable.
        local efi_payload="$WORK_DIR/efi-tmp/EFI"
        local imgsize_kib
        imgsize_kib="$(du -bcs -- "$efi_payload" 2>/dev/null \
            | awk 'function ceil(x){return int(x)+(x>int(x))}
                   function kb(x){return x/1024}
                   END {print ceil((kb($1)+8192)/1024)*1024}')"
        local -a fat_opts=(-C -n ARCHISO_EFI)
        (( imgsize_kib >= 36864 )) && fat_opts+=(-F 32)
        $SUDO mkfs.fat "${fat_opts[@]}" "$efi_img" "$imgsize_kib" >/dev/null || {
            print_error "mkfs.fat failed"; exit 1;
        }
        $SUDO mcopy -i "$efi_img" -s "$efi_payload" :: || {
            print_error "mcopy EFI payload failed"; exit 1;
        }
        judge "Build EFI Eltorito image"
    else
        # Drop the EFI Eltorito branch when no EFI binary is available.
        local -a filtered=()
        local skip=0
        for a in "${xorriso_opts[@]}"; do
            [[ "$a" = "-eltorito-alt-boot" ]] && skip=1
            if [[ $skip -eq 0 ]]; then filtered+=("$a"); fi
        done
        xorriso_opts=("${filtered[@]}")
    fi
    # BIOS boot files. syslinux lays these out differently across distros:
    #   Arch:  /usr/lib/syslinux/bios/{isolinux.bin,*.c32}
    #   Ubuntu: /usr/lib/ISOLINUX/isolinux.bin + /usr/lib/syslinux/modules/bios/*.c32
    # The profile ships syslinux.cfg but not the binaries, so search both
    # layouts (plus the common /usr/share/syslinux) for each needed file.
    local -a sys_dirs=(
        /usr/lib/syslinux/bios
        /usr/lib/ISOLINUX
        /usr/lib/syslinux/modules/bios
        /usr/share/syslinux
    )
    local sys_dest="$WORK_DIR/iso-root/syslinux"
    local f d
    for f in isolinux.bin ldlinux.c32 libcom32.c32 libutil.c32 vesamenu.c32; do
        [[ -f "$sys_dest/$f" ]] && continue
        for d in "${sys_dirs[@]}"; do
            if [[ -f "$d/$f" ]]; then
                mkdir -p "$sys_dest"
                cp "$d/$f" "$sys_dest/" 2>/dev/null || true
                break
            fi
        done
    done
    # -b syslinux/isolinux.bin is unconditional in xorriso_opts, so it must exist.
    [[ -f "$sys_dest/isolinux.bin" ]] || {
        print_error "isolinux.bin not found (searched: ${sys_dirs[*]})"
        print_error "Install syslinux (Arch: syslinux; Ubuntu: syslinux / isolinux)."
        exit 1
    }
    # mkinitcpio creates the initramfs via mktemp (mode 0600, owner root), and
    # copy_kernel uses sudo cp, so those payload files stay unreadable to the
    # normal builder user that runs xorriso. Make the whole ISO tree readable
    # before grafting, otherwise libisofs reports "Access to file is not allowed".
    $SUDO chmod -R a+rX "$WORK_DIR/iso-root"
    xorriso -as mkisofs "${xorriso_opts[@]}" || { print_error "xorriso failed"; exit 1; }
    sha256sum "$out" > "$out.sha256"
    judge "Build ISO: $ISO_NAME.iso"
}

#---------------------------------------------------------------------------
# main
#---------------------------------------------------------------------------
main() {
    need_sudo
    check_config
    read_profiledef

    case "$STAGE" in
        --chroot)
            if rootfs_ready; then
                # Reusing a rootfs built on another host: only generic Linux
                # tools (sudo/chroot/mount) are needed, so no Arch-only tools
                # are required here. Create the cache dir if it wasn't copied.
                mkdir -p "$PACMAN_CACHE_DIR"
                print_info "Reusing existing rootfs at $BUILD_ROOT (cross-host chroot allowed)"
            else
                # No rootfs to reuse: bootstrapping one needs pacstrap and an
                # Arch-family host, so enforce the tool check here.
                check_rootfs_tools
                build_rootfs
            fi
            apply_mods
            enter_chroot
            print_ok "Chroot session finished. Run 'make iso' to repack."
            ;;
        --iso)
            check_iso_tools
            [[ -d "$BUILD_ROOT/usr/lib/modules" ]] || { print_error "No rootfs; run make chroot first"; exit 1; }
            prepare_iso_dirs
            build_initramfs
            cleanup_before_export
            make_squashfs
            copy_kernel
            render_bootloader
            build_efi_binary
            pack_iso
            ;;
        *)
            check_rootfs_tools
            check_iso_tools
            build_rootfs
            apply_mods
            prepare_iso_dirs
            build_initramfs
            cleanup_before_export
            make_squashfs
            copy_kernel
            render_bootloader
            build_efi_binary
            pack_iso
            ;;
    esac
}

main
