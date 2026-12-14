# arch-mini

> 语言 / Language: [English](../README.md) | 中文

arch-mini 用于构建小巧、可引导的 Arch 系列 Live ISO，作为用户自由定制的干净起点。它面向普通用户，目标是用最少的命令构建自己的 Linux，并生成可安装 ISO 用于批量部署。架构沿用 [fedora-Mini](https://github.com/mayloglog/fedora-Mini) 与 [Ubuntu-Mini](https://github.com/mayloglog/Ubuntu-Mini)，工具链使用 Arch 原生的 pacstrap / mkinitcpio / archiso profile。

仓库名是 **arch-mini** 而非 manjaro-mini：archiso 是 Arch 的上游工具，通过 profile 可以同时产出 Arch 原生与 Manjaro 衍生 ISO。profile 位于 `profiles/<distro>/`，由 `TARGET_DISTRO` 选择。

## 项目结构

- `args.sh` — 标识、发行版、缓存、压缩方式、内核参数（`KERNEL_PARAMS` 默认 `cow_spacesize=4G`）等配置的唯一真值源。
- `shared.sh` — 颜色、`judge`、TUI 配色与共享函数。
- `makefile` — 命令语义：`bootstrap`、`chroot`、`iso`、`clean`、`customize`、`menuconfig`。
- `build.sh` — rootfs 与 ISO 的阶段调度。
- `clean_all.sh` — 清理构建产物，保留软件包缓存。
- `mods/` — 按数字顺序在 chroot 内执行的 rootfs 定制模块。
- `profiles/archlinux/`、`profiles/manjaro/` — archiso profile：`profiledef.sh`、`packages.<arch>`、`pacman.conf`、`airootfs/`、`grub/`、`syslinux/`。
- `test/` — 端到端测试脚本。
- `.github/workflows/` — CI 工作流。
- `docs/` — 中文 README 与面向 AI 协作者的踩坑/交接文档。

### 常用命令

在 Arch Linux 或 Manjaro 主机上以普通用户执行（内部使用 sudo）：

```bash
make            # 默认目标 current：检查工具 → pacstrap 新建 rootfs → chroot 应用 mods → 重建 initramfs → 打包 squashfs + ISO
make bootstrap  # 检查非 root、宿主为 Arch/Manjaro，并安装缺失依赖（不构建镜像）
make customize  # TUI：发行版、系统名、可读名称、版本、ISO 卷标、压缩方式、Live 语言 → 写入 args.sh
make menuconfig # TUI：构建选项，当前仅 KEEP_DOWNLOADED_PKGS（是否复用 pacman 缓存）→ 写入 args.sh
make chroot     # rootfs 缺失则先构建、否则复用；应用 mods 后进入交互式 root shell（退出自动卸载），不生成 ISO
make iso        # 基于现有 rootfs 重建 initramfs、squashfs 并生成 ISO + .sha256；无 rootfs 会报错要求先 make chroot
make clean      # 清理 new_building_os/、work/、dist/ 与残留挂载，保留 pacman-cache/
make fix-perms  # 恢复可执行位并将 CRLF 转为 Unix 行尾；其余目标均自动执行
```

产物位于 `dist/`：ISO 与同名 `.sha256` 校验文件。除 `help` 外，每个目标都会先执行 `fix-perms`，所以从 Windows 克隆的仓库无需手工处理 CRLF。

### 手动定制已构建的系统

根文件系统保留在 `new_building_os/`。`make chroot` 在目录不存在时会先从头构建，再打开交互式 root shell（挂载 `/dev`、`/run`、`/proc`、`/sys`、`/dev/pts`，退出时自动卸载）。修改完成后，`make iso` 会基于最终 rootfs 重建 initramfs、重新压缩 squashfs 并生成 ISO；它不会重跑 pacstrap 或 mods，手动修改不会被覆盖。

`make chroot` 退出时**不做任何重建**，因此手动安装桌面或改配置后必须执行 `make iso`。make iso 在任意 Linux 宿主上都能完成（只需通用打包工具，mkinitcpio 在 rootfs 内执行）；只有**新建** rootfs 才需要 Arch/Manjaro 宿主。首次构建流程为 `make bootstrap` → `make customize` → `make`，日常迭代为 `make chroot` → `make iso`。

### 构建前选择最快的 pacman 源

`make` / `make chroot` **新建** rootfs 时，pacstrap 直接复制**宿主**的 `/etc/pacman.d/mirrorlist` 进 rootfs；profile 不带自己的 mirrorlist（`profiles/*/pacman.conf` 全是 `Include = /etc/pacman.d/mirrorlist`）。所以选源要在 **Arch/Manjaro 构建机**上做，用官方 `reflector` 实测速率排序：

```bash
sudo pacman -S reflector                                         # 只需装一次
sudo cp /etc/pacman.d/mirrorlist /etc/pacman.d/mirrorlist.bak    # 先备份
sudo reflector --country China --protocol https --latest 10 --download-timeout 5 --sort rate --save /etc/pacman.d/mirrorlist
sudo pacman -Syy
```

参数含义：`--country China` 只测中国镜像（有代理或国际带宽好可去掉）；`--latest 10` 只取最近 10 小时内同步过的站，避免过期源；`--sort rate` 按实测下载速率排序（选"最快"的关键）；`--download-timeout 5` 防止慢站拖死整个测速。

两种例外：

- **复用已有 rootfs**（日志出现 `Reusing existing rootfs`）：不会重新 pacstrap，chroot 内仍用旧 mirrorlist。把宿主最新源覆盖进去再 `make chroot`：

  ```bash
  sudo cp /etc/pacman.d/mirrorlist new_building_os/etc/pacman.d/mirrorlist
  ```

- **`make iso`**：不下载任何包（mkinitcpio 在 rootfs 内执行），与选源无关，无需处理。

包缓存 `pacman-cache/` 与选源无关，不用动。

## 控制台登录

基础 ISO 的 `root` 密码为空：在 `login:` 提示输入 `root` 后回车即可。`mods/01-base-mod` 配置了 PAM `nullok` 以允许空密码。联网或公开部署前请务必修改。

## 注意事项

- `mkarchiso` 是一次性工具，会自建 rootfs，无法交出可交互的 chroot。为保持与兄弟项目一致的 `make chroot` → `make iso` 语义，`build.sh` 直接用相同的构建块（pacstrap、mkinitcpio、mksquashfs、xorriso）配合 profile 配置完成打包。
- 本地构建通过 `pacman-cache/` 复用下载包（bind mount 进 chroot，并用临时 pacman.conf 把 `CacheDir` 指向它）；`make clean` 不会删除它。CI 设 `CI=1`，每轮故意使用全新的宿主缓存。
- 跨宿主构建：只有**新建 rootfs** 需要 Arch 系列宿主（`pacstrap`）。已有 `new_building_os/` 后，`make chroot` 定制与 `make iso` 打包都能在任意 Linux 宿主上完成；`make iso` 只需通用工具（`squashfs-tools`、`xorriso`、`dosfstools`、`mtools`，Ubuntu 另装 `grub-efi-amd64-bin` 才有可选 EFI 引导）。`mkinitcpio` 在 rootfs 内执行，不依赖宿主；BIOS 引导文件会按 Arch / Ubuntu 两种 syslinux 布局自动查找。搬运时带上 `new_building_os/` 与 `pacman-cache/`，并确认上次 chroot 已正常退出。
- 离线安装到磁盘：两个 profile 的 `packages.x86_64` 都预装 `grub` + `efibootmgr`，最终 ISO 因此可在无网络环境下装到磁盘。`test/install-iso-to-disk.sh` 直接使用 `airootfs.sfs` 里已有的工具（不再 `pacman -Sy`）：去掉 Live 专用的 `archiso` hook、重建 initramfs、装 UEFI GRUB。ISO 自带的 `BOOTX64.EFI` 是面向 Live 介质的 archiso 独立引导镜像，不能直接引导装好的磁盘系统。
- 本仓库刻意不放 `.gitignore`：不要提交 `new_building_os/`、`work/`、`dist/`、`pacman-cache/`。
- 改动前请阅读 [docs/PITFALLS.zh-CN.md](PITFALLS.zh-CN.md)，尤其是从其他机器接手开发的 AI 协作者。
- 在 Live ISO 中临时安装桌面与中文字体、或想固化进 ISO，见 [docs/xfce-installation.zh-CN.md](xfce-installation.zh-CN.md)（含包名、空间、`/usr/bin/X` 缺失等踩坑记录）。
- 安装 Cinnamon 桌面并实现开机自动以 `liveuser` 登录（对齐官方 Live CD），见 [docs/cinnamon-installation.zh-CN.md](cinnamon-installation.zh-CN.md)。
- 安装 KDE Plasma 桌面（SDDM + liveuser 自动登录），见 [docs/kde-installation.zh-CN.md](kde-installation.zh-CN.md)。
- 安装 GNOME 桌面（GDM + liveuser 自动登录、Wayland/X11 坑），见 [docs/gnome-installation.zh-CN.md](gnome-installation.zh-CN.md)。
- 装完桌面后再次修改 ISO 信息（系统名/版本/卷标/压缩/语言，区分哪些 `make iso` 生效、哪些需重建 rootfs、哪些字段无效），见 [docs/iso-recustomize.zh-CN.md](iso-recustomize.zh-CN.md)。
- 用 SSH 调试 VirtualBox 虚拟机、从 Windows 同步工程目录，见 [docs/vbox-ssh-workflow.zh-CN.md](vbox-ssh-workflow.zh-CN.md)（含 openssh 安装、端口转发、scp 同步与属主/嵌套坑）。
