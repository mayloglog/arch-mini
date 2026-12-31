# 在非 Arch 宿主上用容器构建（Ubuntu / Debian 等）

## 1. 什么时候需要容器

项目的构建分两段，对宿主的要求不同：

| 阶段 | 命令 | 宿主要求 |
|---|---|---|
| 新建 rootfs | `make chroot`（目录不存在时） | **必须 Arch/Manjaro**：要跑 `pacstrap` |
| 定制 rootfs | `make chroot`（已有 rootfs，交互式） | 任意 Linux：只需 chroot + 挂载 |
| 打包 ISO | `make iso` | 任意 Linux：只需通用打包工具 |

所以**只有从零新建 rootfs 才需要 Arch 环境**。你的宿主是 Ubuntu 时，用容器跑一个 Arch 环境即可；如果只是搬运已有的 `new_building_os/` 来 `make iso`，不需要容器，直接在 Ubuntu 上装 `squashfs-tools xorriso dosfstools mtools grub-efi-amd64-bin` 就能打包。

本仓库的 GitHub Actions（`.github/workflows/build-arch-iso.yml`）就是这套容器方案的现成范例。

> 规则：所有自动化构建只允许手动触发（`workflow_dispatch`），不要给 CI 加 `push` / 定时等自动触发器，以免耗尽 GitHub Actions 免费额度。

## 2. 一次性准备

```bash
sudo apt install docker.io
docker pull archlinux:base
```

## 3. 全自动构建（一条命令出 ISO）

在项目根目录执行（`$PWD` 就是挂载进容器的项目目录）：

```bash
docker run -it --rm --privileged \
  -v "$PWD:/workspace" \
  -e TARGET_DISTRO=archlinux \
  -e TARGET_NAME=arch-base \
  -e TARGET_BUSINESS_NAME="Arch Linux Base" \
  -e SQUASHFS_COMPRESSION=xz \
  -e LANGUAGES=zh_CN.UTF-8 \
  -e MANJARO_BRANCH=stable \
  -e ENABLE_SSH=1 \
  -e CI=0 \
  archlinux:base bash -lc '
    set -e
    pacman -Syu --noconfirm --needed \
      bash coreutils pacman archiso mkinitcpio \
      squashfs-tools xorriso syslinux grub dosfstools mtools sudo wget libnewt
    useradd -m -G wheel builder
    echo "builder ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/builder
    chown -R builder:builder /workspace
    cd /workspace
    su -p builder -c "bash build.sh"
  ' 2>&1 | tee build.log
```

可选变量（与 CI 一致）：

| 变量 | 说明 |
|---|---|
| `TARGET_DISTRO` | `archlinux`（默认）或 `manjaro` |
| `MANJARO_BRANCH` | `stable` / `testing` / `unstable`，仅 manjaro 生效 |
| `ENABLE_SSH` | `1` 装 SSH 且 root 密码为 `root`；`0` 纯控制台、root 空密码 |
| `LANGUAGES` | Live 系统默认语言，如 `zh_CN.UTF-8` |
| `SQUASHFS_COMPRESSION` | `xz` / `zstd` / `gzip` / `lzo` |
| `CI` | `1` = 不复用 pacman 缓存、每轮全新下载（CI 用）；`0` 或**不设置** = 复用项目内 `pacman-cache/`，见第 7 节 |

## 4. 交互式定制（容器里装桌面再打包）

先用 `-it` 进容器，准备环境与全自动方式相同，但最后交给交互 shell：

```bash
docker run -it --rm --privileged \
  -v "$PWD:/workspace" -e TARGET_DISTRO=archlinux -e CI=0 \
  archlinux:base bash -lc '
    set -e
    pacman -Syu --noconfirm --needed \
      bash coreutils pacman archiso mkinitcpio \
      squashfs-tools xorriso syslinux grub dosfstools mtools sudo wget libnewt
    useradd -m -G wheel builder
    echo "builder ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/builder
    chown -R builder:builder /workspace
    exec su -p builder
  '
```

在容器内的 builder shell 里：

```bash
cd /workspace
make chroot          # 建 rootfs + 跑 mods，完成后进入交互式 chroot
# ...在 chroot 内装 Cinnamon、改语言、配网络等，见对应桌面文档...
exit                 # 退出 chroot，回到容器 shell
make iso             # 基于最终 rootfs 打包
exit                 # 退出容器
```

## 5. 文件放在哪里

- **构建产物**：因为 `-v "$PWD:/workspace"` 挂载了项目目录，`new_building_os/`、`work/`、`dist/*.iso` 直接落在宿主机项目里，容器 `--rm` 退出后仍在。
- **容器镜像与可写层**：由 Docker 管，默认在 `/var/lib/docker`，与项目无关。清理用 `docker image rm archlinux:base` 或 `docker system prune`。
- **属主**：容器内 `chown -R builder:builder /workspace` 改的是宿主机上这些文件的属主，回到 Ubuntu 后可能需要 `sudo chown -R "$USER"` 才能直接操作。

## 6. 复用 pacman 缓存加速重复构建

`build.sh` 用两个变量决定是否复用下载好的包（`use_local_cache()`）：

```
KEEP_DOWNLOADED_PKGS == "1"  且  CI != "1"   →  启用项目内 pacman-cache/
```

- `KEEP_DOWNLOADED_PKGS` 默认就是 `1`（`make menuconfig` 可改），不用动。
- 关键是 `CI`：**设成 `0` 或干脆不传**（默认值为 0），就会启用本地缓存；设成 `1` 则故意全新下载。

启用后，缓存落在宿主机项目的 `pacman-cache/pkg/`，通过 bind mount 进 chroot。下次在同一目录重跑（即使换了容器），已下载的包直接复用，pacstrap 只补缺失的包。`make clean` 不会删除 `pacman-cache/`，所以缓存能跨清理保留。

**容器场景要点**：因为缓存目录在挂载的 `/workspace` 里，务必用 `-v "$PWD:/workspace"` 挂项目目录（而不是容器内临时路径），否则退出 `--rm` 容器后缓存随可写层丢失。想完全忽略旧缓存重新下载时，删掉宿主机 `pacman-cache/` 或临时设 `CI=1`。

> CI 仍建议保持 `CI=1`：每轮全新环境，避免缓存污染与容量膨胀。只有本地容器反复构建同一 profile 时才需要 `CI=0`。

## 7. 关键约束与踩坑

1. **`--privileged` 不能省**：脚本里有 `chroot`、bind mount、`mount -B /dev /run`，普通容器权限不够。
2. **不要用 root 直接跑 build.sh**：`make bootstrap` 会检查 `id -u`；建带 NOPASSWD sudo 的 `builder` 用户再 `su` 过去，与 CI 保持一致。
3. **镜像源**：`archlinux:base` 默认 mirrorlist 可能很慢，可先进容器跑 `reflector` 或换源；项目本身在 pacstrap 前会按地区测速选源。
4. **磁盘**：rootfs + squashfs + ISO 至少留 10G+；构建机还要放 Docker 镜像。
5. **内核无关**：容器共享宿主内核，但 ISO 里的内核由 pacstrap 安装，与 Ubuntu 内核无关；`mkinitcpio` 在 rootfs 内执行。
6. **CRLF**：从 Windows 克隆的仓库，`make` 各目标会自动 `fix-perms` 转行尾；直接进入 `build.sh` 前先执行一次 `make fix-perms`。
7. **非交互喂 chroot 命令**：若不用 `-it` 而用 stdin 喂命令，sudo 凭证已缓存时多喂的密码行会漏进 chroot 变成 `<密码>: command not found`，优先用交互式 `-it`。
