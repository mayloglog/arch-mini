# arch-mini

> 语言 / Language: [English](../README.md) | 中文

arch-mini 用于构建小巧、可引导的 Arch 系列 Live ISO，作为用户自由定制的干净起点。它面向普通用户，目标是用最少的命令构建自己的 Linux，并生成可安装 ISO 用于批量部署。架构沿用 [fedora-Mini](https://github.com/mayloglog/fedora-Mini) 与 [Ubuntu-Mini](https://github.com/mayloglog/Ubuntu-Mini)，工具链使用 Arch 原生的 pacstrap / mkinitcpio / archiso profile。

archiso 是 Arch 的上游工具，通过 profile 可以同时产出 Arch 原生与 Manjaro 衍生 ISO。profile 位于 `profiles/<distro>/`，由 `TARGET_DISTRO` 选择。

### 常用命令

在 Arch Linux 或 Manjaro 主机上以普通用户执行（内部使用 sudo）：

```bash
make            # 默认目标 current：检查工具 → pacstrap 新建 rootfs → chroot 应用 mods → 重建 initramfs → 打包 squashfs + ISO
make bootstrap  # 检查非 root、宿主为 Arch/Manjaro，并安装缺失依赖（不构建镜像）
make cfg        # (= make customize) TUI：发行版（选 manjaro 会再问分支）、是否自动安装 SSH（y/n）、系统名、可读名称、版本、ISO 卷标、压缩方式、镜像地区、Live 语言 → 写入 args.sh
make menuconfig # TUI：构建选项，当前仅 KEEP_DOWNLOADED_PKGS（是否复用 pacman 缓存）→ 写入 args.sh
make chroot     # rootfs 缺失则先构建、否则复用；应用 mods 后进入交互式 root shell（退出自动卸载），不生成 ISO
make iso        # 基于现有 rootfs 重建 initramfs、squashfs 并生成 ISO + .sha256；无 rootfs 会报错要求先 make chroot
make clean      # 清理 new_building_os/、work/、dist/ 与残留挂载，保留 pacman-cache/
make fix-perms  # 恢复可执行位并将 CRLF 转为 Unix 行尾；其余目标均自动执行
```

产物位于 `dist/`：ISO 与同名 `.sha256` 校验文件。除 `help` 外，每个目标都会先执行 `fix-perms`，所以从 Windows 克隆的仓库无需手工处理 CRLF。默认（`make customize` 的"自动安装 SSH"选 **y**）ISO 预装并配置好 OpenSSH、`root` 密码为 **root**；选 **n** 则是纯控制台系统、`root` 密码为空。详见[控制台与 SSH 登录](#控制台与-ssh-登录)。

### 手动定制已构建的系统

推荐工作流程为：`make cfg`自定义系统参数→`make chroot`按你的参数生成最小化chroot底座→在chroot中安装你自己需要的桌面环境、包，配置你自己的系统设置、工作环境→退出chroot，使用`make ISO`打包成ISO。

因为 Arch/Manjaro 官方安装器需要自写配置，本工程附带一个已经写好、可以直接使用的安装器：在 chroot 阶段手动拷贝 `calamares/` 文件夹到 chroot 中，直接运行 `install.sh` 即可为 ISO 添加一个名为 **Install Linux** 的安装器（菜单中只保留这一个入口）。详见 [calamares-installer.zh-CN.md](calamares-installer.zh-CN.md)，方案调研见 [calamares-research.zh-CN.md](calamares-research.zh-CN.md)。

首次构建流程为 `make bootstrap` → `make cfg` → `make`，日常迭代为 `make chroot` → `make iso`。

`make chroot` 退出时**不做任何重建**，因此手动安装桌面或改配置后必须执行 `make iso`。make iso 在任意 Linux 宿主上都能完成（只需通用打包工具，mkinitcpio 在 rootfs 内执行）；只有**新建** rootfs 才需要 Arch/Manjaro 宿主。

根文件系统保留在 `new_building_os/`。`make chroot` 在目录不存在时会先从头构建，再打开交互式 root shell（挂载 `/dev`、`/run`、`/proc`、`/sys`、`/dev/pts`，退出时自动卸载）。修改完成后，`make iso` 会基于最终 rootfs 重建 initramfs、重新压缩 squashfs 并生成 ISO；它不会重跑 pacstrap 或 mods，手动修改不会被覆盖。

### 用 Cubic-Omni 定制 ISO（图形界面）

如果你更习惯图形化操作，而不是 `make chroot` → `make iso` 的命令行流程，可以用 [Cubic-Omni](https://github.com/mayloglog/cubic-omni) 直接重新打包 arch-mini 生成的 ISO。它是 maylog 维护的 Cubic（Custom Ubuntu ISO Creator）分支，在保留原版 Debian 行为的基础上新增了 **Arch/Manjaro archiso**（以及 Fedora）支持。它以 `cubic-omni` 为包名与原来的 `cubic` 并存，有独立命令（`cubic-omni`）、菜单项和配置文件目录（`~/.config/cubic-omni/`）。

先按宿主发行版安装对应包（Arch/Manjaro 用 `.pkg.tar.zst`、Debian/Ubuntu 用 `.deb`、Fedora/RHEL 用 `.rpm`——见该仓库的 GitHub Actions 产物及其 `docs/BUILD.md`），然后：

1. 运行 `cubic-omni`，选择项目目录。
2. 选择 **Arch / Manjaro** 发行版系列。这个系列是在 Project 页面**手动选择**的，不会根据 ISO 文件名猜测。
3. 把 `dist/` 里生成的 ISO 选为源镜像。
4. **Extract（解包）**——archiso 布局会自动识别（`arch/x86_64/airootfs.sfs`、`arch/boot/x86_64/vmlinuz`、`initramfs.img`、`boot/<uuid>.uuid`）。
5. **Customize（定制）**——在 chroot 终端里装包、改配置。Packages 页面从 `var/lib/pacman/local/*/desc` 离线读取已安装包，无需 `pacman` 或联网；删除包会在重新打包前用 `pacman -R --noconfirm --nodeps` 应用。
6. **Generate（生成）**——Cubic-Omni 重新压缩 squashfs、重算 `airootfs.sha512`；如果改了卷标，还会重命名 `boot/<uuid>.uuid` 标记，并改写 GRUB 与 syslinux 配置里的 `archisosearchuuid=`。

注意事项：

- 生成阶段需要桌面 GUI 会话。纯 SSH、无图形界面的机器可以做识别，但无法最终产出 ISO。
- 内核选择会写入 archiso 固定的引导路径，**不会**添加 Debian casper 的 `boot=` 参数。在 chroot 里升级内核后，请把 Kernel 页的来源切到 chroot 内核再重新生成。
- 这是本项目 `make chroot` → `make iso` 流程之外的另一种方式，后者仍是主要的脚本化路径。Cubic-Omni 也能打开 **Manjaro 官方** ISO（四层 squashfs）：它会把各层合并成单个 `rootfs.sfs`，并重算 `rootfs.md5`。

### 项目结构

- `args.sh` — 标识、发行版、缓存、压缩方式、内核参数（`KERNEL_PARAMS` 默认 `cow_spacesize=4G`）等配置的唯一真值源。
- `shared.sh` — 颜色、`judge`、TUI 配色与共享函数。
- `makefile` — 命令语义：`bootstrap`、`chroot`、`iso`、`clean`、`customize`（别名 `cfg`）、`menuconfig`。
- `build.sh` — rootfs 与 ISO 的阶段调度。
- `clean_all.sh` — 清理构建产物，保留软件包缓存。
- `mods/` — 按数字顺序在 chroot 内执行的 rootfs 定制模块。
- `profiles/archlinux/`、`profiles/manjaro/` — archiso profile：`profiledef.sh`、`packages.<arch>`、`pacman.conf`、`airootfs/`、`grub/`、`syslinux/`。
- `test/` — 端到端测试脚本。
- `.github/workflows/` — CI 工作流。
- `docs/` — 中文 README 与面向 AI 协作者的踩坑/交接文档。

### 构建真正的 Arch 或 Manjaro ISO

`TARGET_DISTRO`（用 `make customize` 设置）选择 `profiles/archlinux/` 或 `profiles/manjaro/`，各自构建出该发行版的真系统——在 Arch 宿主上两者都能构建。`build.sh` 自动处理差异：

- **废弃仓库**：构建用的临时 `pacman.conf` 会剥离 `community`、`testing`、`staging` 段（Arch 已把 `community` 并入 `extra`，2025-03-01 从镜像移除）。残留的 `[community]` 会在每个镜像报 `community.db ... 404`。
- **manjaro 用自己的源，不用宿主的**：`profiles/manjaro/mirrorlist` 指向 `manjaro/stable/$repo/$arch`。`build.sh` 让 pacstrap 使用它并把它装进 rootfs，所以即使在 Arch 构建机上，产出的系统 `pacman` 也用 **Manjaro** 源。信任链通过 `pacman-key --populate archlinux manjaro` 建立（Manjaro 包需要两个 keyring）。
- **Manjaro 分支选择**：在 `make customize` 选 `manjaro` 后，会再弹出一个菜单选择仓库分支：`stable`（默认，经过测试）、`testing`（较新，测试较少）、`unstable`（每天与 Arch 同步）。结果存为 `args.sh` 里的 `MANJARO_BRANCH`；Arch 没有对应概念，所以选 `archlinux` 时**不会**出现这个问题。所选分支决定 pacstrap、装进 rootfs 的镜像、以及 chroot 内 `pacman-mirrors` 测速的 `/manjaro/<branch>/$repo/$arch` 路径；分支通过本地改写 mirrorlist 与 `/etc/pacman-mirrors.conf` 锁定（不联网、不用会挂死的 `--set-branch`），因此复用 rootfs 时切分支也生效。
- **manjaro 上的 archiso hook**：Manjaro stable 不带 `archiso` / `mkinitcpio-archiso`，而自研体系启动 Live ISO 需要它们。build.sh 从 Arch 构建宿主把这两个通用 mkinitcpio hook 文件复制进 rootfs（宿主需 `make bootstrap` 装的 `archiso` 包）；系统包仍 100% 是 Manjaro 的。

> Manjaro **官方** ISO profile（`https://code.manjaro.org/profiles/iso-profiles`）用的是另一套工具链（`buildiso` + 四层 squashfs + Calamares），本项目不使用：两个发行版都保持自研的单层 ISO 与 `make chroot` → `make iso` 工作流。

### 自动测速选源（按发行版各走各源）

选源已自动化，且**不会用 Arch 的 reflector 去测 Manjaro 的源**（那样量的是 Arch 仓库，对 manjaro 构建毫无加速）：

1. **pacstrap 之前**：`build.sh` 对引导配置实际指向的 mirrorlist（manjaro 用 `profiles/manjaro/mirrorlist`，arch 用宿主列表）用 `curl` 逐个实测下载耗时并排序，让 pacstrap 从最快的镜像下载。这一步刻意做得与发行版无关：**Arch 宿主构建 Manjaro 时测的是 Manjaro 源**。
2. **chroot 内**：pacstrap 之后、跑 mods 之前，用目标系统自己的工具把快源写进最终 ISO——Arch 用 `reflector`，Manjaro 用 `pacman-mirrors`。**`make customize` 里选的地区**在这一步生效（`reflector --country <地区>` / `pacman-mirrors --method rank --country <地区>`；`all` 表示不限地区）。

执行 `make customize`，选 **Mirror region**：`China`（默认）、`all`、`Asia`，或自定义国家列表（`China,Germany` 这种写法）。结果存为 `args.sh` 里的 `MIRROR_REGION`，供第 2 步使用。若要关闭全部测速（沿用原 mirrorlist），在 `args.sh` 设 `MIRROR_RANK=0`。

几点说明：

- **复用已有 rootfs**（日志出现 `Reusing existing rootfs`）：不会重新 pacstrap，但 chroot 内那一步仍会按 `make customize` 的设置刷新 mirrorlist，无需手工复制。
- **`make iso`**：不下载任何包（mkinitcpio 在 rootfs 内执行），与选源无关。
- 包缓存 `pacman-cache/` 与选源无关，不用动。

## 控制台与 SSH 登录

是否配置 SSH、以及 `root` 密码由 `make customize` 的 **自动安装 SSH** 问题决定（存为 `args.sh` 的 `ENABLE_SSH`，默认 **y**），由 `mods/02-ssh-mod` 在 `make` 和 `make chroot` 阶段应用：

| 选择        | `root` 密码 | SSH                                                                        |
| --------- | --------- | -------------------------------------------------------------------------- |
| **y**（默认） | `root`    | 预装 `openssh`、`sshd.service` 开机自启、允许 root 密码登录——引导后即可 SSH                   |
| **n**     | 空         | 不装 `openssh`、不开/停 `sshd`——纯控制台系统，在 `login:` 用 `root` + 空密码登录（PAM `nullok`） |

`make customize` 在复用 rootfs 时也有效：y/n 切换是**权威**的——`02-ssh-mod` 会撤销上一次的模式（设置或清空 root 密码、启用或禁用 sshd），所以重建后 `make iso` 反映新选择。

**选 y 时**：Live 系统拿到 IP 后（有线 DHCP 由 `mods/01-base-mod` 自动配置），用 `ssh root@<ip>` 连接。在控制台用 `ip addr` 查看 IP（或查 DHCP / VirtualBox NAT 租约）。VirtualBox NAT 场景需加端口转发（宿主 `127.0.0.1:<主机端口>` → 客户机 `22`），再执行 `ssh -p <主机端口> root@127.0.0.1`；详见 [vbox-ssh-workflow.zh-CN.md](vbox-ssh-workflow.zh-CN.md)。host key 在首次启动时生成，每次启动都会变化。

> 安全：默认的 `root` / `root`（y）和空密码 root（n）都仅供本地/Live 调试。联网或公开部署前请用 `passwd root` 设置密码并关闭密码登录。

## 注意事项

- `mkarchiso` 是一次性工具，会自建 rootfs，无法交出可交互的 chroot。为保持与兄弟项目一致的 `make chroot` → `make iso` 语义，`build.sh` 直接用相同的构建块（pacstrap、mkinitcpio、mksquashfs、xorriso）配合 profile 配置完成打包。
- 本地构建通过 `pacman-cache/` 复用下载包（bind mount 进 chroot，并用临时 pacman.conf 把 `CacheDir` 指向它）；`make clean` 不会删除它。CI 设 `CI=1`，每轮故意使用全新的宿主缓存。
- 跨宿主构建：只有**新建 rootfs** 需要 Arch 系列宿主（`pacstrap`）。已有 `new_building_os/` 后，`make chroot` 定制与 `make iso` 打包都能在任意 Linux 宿主上完成；`make iso` 只需通用工具（`squashfs-tools`、`xorriso`、`dosfstools`、`mtools`，Ubuntu 另装 `grub-efi-amd64-bin` 才有可选 EFI 引导）。`mkinitcpio` 在 rootfs 内执行，不依赖宿主；BIOS 引导文件会按 Arch / Ubuntu 两种 syslinux 布局自动查找。搬运时带上 `new_building_os/` 与 `pacman-cache/`，并确认上次 chroot 已正常退出。
- 离线安装到磁盘：两个 profile 的 `packages.x86_64` 都预装 `grub` + `efibootmgr`，最终 ISO 因此可在无网络环境下装到磁盘。`test/install-iso-to-disk.sh` 直接使用 `airootfs.sfs` 里已有的工具（不再 `pacman -Sy`）：去掉 Live 专用的 `archiso` hook、重建 initramfs、装 UEFI GRUB。ISO 自带的 `BOOTX64.EFI` 是面向 Live 介质的 archiso 独立引导镜像，不能直接引导装好的磁盘系统。
- 本仓库刻意不放 `.gitignore`：不要提交 `new_building_os/`、`work/`、`dist/`、`pacman-cache/`。
- 改动前请阅读 [docs/PITFALLS.zh-CN.md](PITFALLS.zh-CN.md)，尤其是从其他机器接手开发的 AI 协作者。
- 在 Live ISO 中临时安装桌面与中文字体、或想固化进 ISO，见 [docs/xfce-installation.zh-CN.md](xfce-installation.zh-CN.md)（含包名、空间、`/usr/bin/X` 缺失等踩坑记录）。
- 安装 Cinnamon 桌面并实现开机自动以 `liveuser` 登录（对齐官方 Live CD），见 [docs/cinnamon-installation.zh-CN.md](cinnamon-installation.zh-CN.md)。
- 把 LightDM 登录界面改成 Linux Mint 风格（壁纸背景 + 半透明登录卡片，`lightdm-slick-greeter`），见 [docs/lightdm-mint-login.zh-CN.md](lightdm-mint-login.zh-CN.md)。
- 安装 KDE Plasma 桌面（SDDM + liveuser 自动登录），见 [docs/kde-installation.zh-CN.md](kde-installation.zh-CN.md)。
- 安装 GNOME 桌面（GDM + liveuser 自动登录、Wayland/X11 坑），见 [docs/gnome-installation.zh-CN.md](gnome-installation.zh-CN.md)。
- 装完桌面后再次修改 ISO 信息（系统名/版本/卷标/压缩/语言，区分哪些 `make iso` 生效、哪些需重建 rootfs、哪些字段无效），见 [docs/iso-recustomize.zh-CN.md](iso-recustomize.zh-CN.md)。
- 把生成的 ISO 装到磁盘：解包 rootfs（保留定制）vs 用安装器全新安装、archinstall/Calamares 用法、Manjaro 安装器为何不能直接用，见 [docs/install-your-iso.zh-CN.md](install-your-iso.zh-CN.md)。
- Calamares（GUI 安装）方案调研：是否需要脚本、网上现成方案对比、arch-mini 两 profile 的适配差异与路线选择，见 [docs/calamares-research.zh-CN.md](calamares-research.zh-CN.md)。
- 给 ISO 打包 Calamares GUI 安装器（GUI 分区/格式化/挂载/用户密码 + 解包 squashfs + 收尾脚本），含把安装器装进 rootfs 再打 ISO 的完整步骤，见 [docs/calamares-installer.zh-CN.md](calamares-installer.zh-CN.md)；实现在仓库 `calamares/` 目录。
- 用 SSH 调试 VirtualBox 虚拟机、从 Windows 同步工程目录，见 [docs/vbox-ssh-workflow.zh-CN.md](vbox-ssh-workflow.zh-CN.md)（含 openssh 安装、端口转发、scp 同步与属主/嵌套坑）。
- 在 Ubuntu 等非 Arch 宿主上用容器构建（archlinux:base + --privileged + 非 root 构建用户），全自动与交互式两种流程、产物位置与踩坑，见 [docs/container-build.zh-CN.md](container-build.zh-CN.md)。
