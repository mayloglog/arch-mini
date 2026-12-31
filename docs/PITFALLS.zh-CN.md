# arch-mini 踩坑与开发注意事项

> 面向多机协作的 AI 开发助手与定制者。代码真值源始终是脚本本身；本文与代码冲突时以代码为准，仍不确定就停下询问用户。

## 给 AI 开发助手的硬性规则

1. 执行中**有任何疑问立即停下询问用户**，不猜测、不自行假设后继续。
2. **任何网页 / API 无法访问时立即停下**，把网址原样发给用户手动尝试，不猜内容、不擅自换源绕过。
3. 验证不能省：未验证就如实说，不能声称已验证。

## 快速索引

| 现象 | 分类 | 章节 |
|---|---|---|
| 命名/arch-mini 还是 manjaro-mini | 架构 | [A](#a-命名与架构) |
| 终端中文豆腐块 / 选择 Live 语言 | 语言 | [A](#a-命名与架构) |
| mkarchiso 不能两阶段开发 | 架构 | [A](#a-命名与架构) |
| 误提交构建产物 | 工作区 | [B](#b-工作区) |
| 直接跑 `test/*.sh` 报 `/bin/bash^M: 错误的解释器` | CRLF 行尾 | [B](#b-工作区) |
| `test/*.sh` heredoc 报 `root: 未绑定的变量` | 脚本 | [G](#g-ssh-与脚本调试) |
| `Moved N cached package(s)` 后 `pacman-cache/pkg` 仍为空 | 缓存被 cleanup 删掉 | [C](#c-rootfs-构建) |
| SSH 密码正确却报 `Permission denied` | SSH | [G](#g-ssh-与脚本调试) |
| pacstrap/presets 不生效、无登录提示 | rootfs | [C](#c-rootfs-构建) |
| 所有包 `target not found`（Windows 共享目录构建） | CRLF 行尾 | [C](#c-rootfs-构建) |
| 手动装 lightdm 后服务秒退、`start-limit-hit`、无 greeter | rootfs | [C](#c-rootfs-构建) |
| 中文 locale 不生效 | rootfs | [C](#c-rootfs-构建) |
| 换系统后 `make chroot` / `make iso` 报 `Missing tool` | 跨宿主 | [C](#c-rootfs-构建) |
| ISO 离线装磁盘时 `pacman` 解析不到镜像 / 缺 `grub-install` | 离线安装 | [C](#c-rootfs-构建) |
| VBox 报 `failed to load Boot0001 ... Not Found`、无启动项、掉 `grub rescue>` | 离线安装 | [C](#c-rootfs-构建) |
| `isolinux.bin` 找不到、xorriso 失败 | 跨宿主 | [C](#c-rootfs-构建) |
| 启动卡住、EFI 无法引导 | ISO | [D](#d-iso-打包与启动) |
| `[FAILED] Failed to start Switch Root`、随后 `root account is locked` | initramfs | [D](#d-iso-打包与启动) |
| CI 构建失败 | CI | [E](#e-github-actions) |
| `target not found: whiptail` | 包名 | [F](#f-包名与工具参数坑) |
| `pacstrap` 报无效选项 | 工具参数 | [F](#f-包名与工具参数坑) |
| `mkinitcpio -p archiso` 不生成镜像 | 工具参数 | [F](#f-包名与工具参数坑) |
| `mksquashfs: Unrecognised compressor option -Xdict-size` | 工具参数 | [F](#f-包名与工具参数坑) |
| `mcopy EFI payload failed` / `Disk full` | EFI 镜像 | [F](#f-包名与工具参数坑) |
| `xorriso Access to file is not allowed` | 权限 | [F](#f-包名与工具参数坑) |
| GRUB `vmlinuz not found` / `load the kernel first` | 路径/root | [D](#d-iso-打包与启动) |
| `device '/dev/disk/by-label/...' not found` / 落入 `[rootfs ~]#` | 卷定位 | [D](#d-iso-打包与启动) |
| 装 XFCE/大包时 pacman 报空间不足、根分区只有 256M | CoW 可写层 | [D](#d-iso-打包与启动) |
| `lsblk` 无输出、`/dev/sr*` / `/dev/sd*` 不存在 | initramfs | [D](#d-iso-打包与启动) |
| Calamares 报 `unpackfs source not found`（Ventoy / `copytoram`） | 安装器 | [G](#g-ssh-与脚本调试) |
| 装完无法引导、ESP 被写成 BIOS `grub/`，需进 BIOS 选 WindowsEFI | 安装器/引导 | [G](#g-ssh-与脚本调试) |
| GRUB 菜单无 Windows 项、Windows 回退引导被覆盖 | 双启动 | [G](#g-ssh-与脚本调试) |
| 开机无 IP、需手动配网络 | 网络 | [D](#d-iso-打包与启动) |
| 缓存目录里的包莫名变空/被删 | 缓存 | [C](#c-rootfs-构建) |
| `failed to commit transaction (download library error)`、单个 `.sig` 超时 | 缓存/网络 | [C](#c-rootfs-构建) |

## A. 命名与架构

- 仓库名 **arch-mini**，不是 manjaro-mini：上游工具是 `archiso`；profile 机制可同时覆盖 Arch 原生和 Manjaro 衍生，反之不行。
- `mkarchiso` 是一次性工具：它自建 `work/x86_64/airootfs`、从 `packages.<arch>` 安装，无法把 rootfs 交回给用户交互定制，且其 airootfs overlay 不保留权限（强制 644/755 root:root）。因此本项目**不调用 mkarchiso**，而是直接驱动同样的构建块：`pacstrap` → `mkinitcpio` → `mksquashfs` → `xorriso`，同时复用 profile 的 `profiledef.sh` / `grub` / `syslinux` 配置。
- 两阶段语义与兄弟项目一致：`make chroot`（构建 rootfs + 应用 mods + 交互）→ `make iso`（重建 initramfs + squashfs + ISO）。`make` 一次完成全部。
- Arch/Manjaro 是滚动发行，不需要 Ubuntu 那种 release codename / suite 输入；本项目没有 `TARGET_UBUNTU_VERSION` 对应项，不需要删除任何 TUI 项。`make customize` 保留 `ISO version`（仅用于产物命名，默认 `1.0.0`）和压缩方式选择。默认压缩为 `xz`（squashfs 与 initramfs 均为 xz），CI 也必须以 `-e SQUASHFS_COMPRESSION=xz` 覆盖，否则 `args.sh` 的默认值会被 CI 环境变量盖掉。
- **Live 语言可选，默认英文**：`args.sh` 的 `LANGUAGES`（空格分隔的 UTF-8 locale 列表，默认 `en_US.UTF-8`）是唯一来源。`make customize` 用 whiptail `--checklist` 多选，第一个选中的成为 `/etc/locale.conf` 的 `LANG`；`build.sh` 把它写进 `$BUILD_ROOT/root/mods/languages.conf`，`mods/01-base-mod` 据此在 `/etc/locale.gen` 里启用对应 locale 并 `locale-gen`。以前 mod 硬编码 `LANG=zh_CN.UTF-8`，tty1 控制台字体没有汉字字形，pacman 的中文输出全变豆腐块——不要改回硬编码。CI 的 `workflow_dispatch` 有 `language` 下拉项（仿 Fedora 的 `fedora_version`/`compression` 输入），经 `env.LANGUAGES` → `docker run -e LANGUAGES` 传入；push 触发时回退到 `en_US.UTF-8`。**已装到磁盘的系统想切换到中文**（启用 `zh_CN.UTF-8` locale + 装中文字体，Arch 没有 `langpacks-zh_CN` 这种包）的完整命令见 [xfce-installation.zh-CN.md](xfce-installation.zh-CN.md) 第 6 节。

### profiledef.sh 关键变量（据官方 README.profile.rst）

- 文件名为 `<iso_name>-<iso_version>-<arch>.iso`。
- `install_dir` 只能含 `[a-z0-9]`，ISO 模式不超过 30 字符。
- `bootmodes` 合法值：`bios.syslinux`、`uefi.grub`、`uefi.systemd-boot`；x86_64 的 GRUB/systemd-boot 会自动加 IA32 混合模式支持。
- `packages.<arch>` 中 `mkinitcpio` 与 `mkinitcpio-archiso` **必需**（官方 issue #30）。
- 模板标识符：`%ARCHISO_LABEL%`、`%INSTALL_DIR%`、`%ARCH%`、`%KERNEL_PARAMS%`、`%ARCHISO_UUID%`、`%ARCHISO_SEARCH_FILENAME%`。

## B. 工作区

- 本仓库**没有 `.gitignore`**：提交前人工避开 `new_building_os/`、`work/`、`dist/`、`pacman-cache/`、`*.iso`、`*.sha256`。
- 权限位 / CRLF 交给 `make fix-perms`；不要手工 chmod 所有文件。**`test/*.sh` 也在覆盖范围内**：Windows 上 `core.autocrlf=true` 让工作区 `*.sh` 带 CRLF，直接把仓库拷到 Linux（或经共享目录挂载）再跑 `sudo ./test/install-iso-to-disk.sh`，内核会把 shebang `#!/bin/bash\r` 当成解释器 `/bin/bash^M`，报 `/bin/bash^M: 错误的解释器: 没有那个文件或目录`；经 `sudo` 调用常报 `sudo: 无法执行 '...': 没有那个文件或目录 (os error 2)`——两者都是同一个 `\r` 问题，不是脚本缺失或 bash 未安装。Git 索引里 `*.sh` 都是 `100644`，新机器不跑 `fix-perms` 还会先遇到 Permission denied。临时补救：`sed -i 's/\r$//' test/*.sh && chmod +x test/*.sh`；`sudo bash test/xxx.sh` 也绕不开，bash 同样会把行尾 `\r` 带进参数。
- `make clean` 保留 `pacman-cache/`：它是下载缓存，删除会拖慢重复构建。

## C. rootfs 构建

- **Manjaro 构建在 `pacstrap` 阶段所有镜像 `community.db failed to download ... 404`**：不是网络问题，是 `profiles/manjaro/pacman.conf` 里残留了废弃的 `[community]` 仓库段。Arch 在 2023 年 git 迁移时把 `[community]` 合并进 `[extra]`，2025-03-01 起从所有镜像移除，`community.db` 已不存在。`archlinux/pacman.conf` 早已删掉该段，manjaro profile 漏改，导致 `pacstrap -Sy` 在同步数据库阶段就整笔失败（重试 N 次都一样，因为不是抖动）。**脚本已自动处理**：`profiles/manjaro/pacman.conf` 已删掉该段；`build.sh` 的 `sanitize_pacman_conf()` 还会在每次 `build_rootfs` 时对构建用临时 conf 再剥离一遍 `community` / `community-testing` / `testing` / `staging` 等已废弃段，所以即使 profile 被改回旧内容也不会再 404（只改临时 conf，最终 rootfs 里仍是 profile 原版严格配置）。

- **在 Arch 宿主上选 manjaro profile，`pacstrap` 报 `target not found: manjaro-keyring` / `manjaro-system`**：这些 Manjaro 专属包不在 Arch 仓库，而 profile 原本的 `Include = /etc/pacman.d/mirrorlist` 指向**宿主**的源。**脚本已自动处理**：`profiles/manjaro/mirrorlist` 提供 `manjaro/stable/$repo/$arch` 镜像，`build.sh` 的 `make_bootstrap_conf()` 把 pacstrap 用的临时 conf 的 `Include` 重定向到它，并在 pacstrap 后把该 mirrorlist 装进 rootfs 的 `/etc/pacman.d/mirrorlist`（否则 pacstrap 会把宿主 Arch 的源复制进去，导致成品 ISO 的 pacman 指向 Arch）。因此 Arch 宿主也能构建出用 Manjaro 源的真 Manjaro。

- **千万别用宿主 Arch 的 `reflector` 给 manjaro 构建测速**：`reflector` 拉的是 Arch MirrorStatus，写出来的 `Server = .../archlinux/$repo/os/$arch` 对 Manjaro 完全无效（连 `manjaro/stable` 路径都没有），把成品 ISO 的源改成它只会让 pacman 装不到 manjaro 专属包。正确做法是分两处、各用各的源：`build.sh` 的 `rank_mirrorlist_for_pacstrap()` 在 pacstrap 前用 `curl` 对**引导配置实际指向的 mirrorlist** 测速（manjaro 指向 `profiles/manjaro/mirrorlist`，是 manjaro 源），与发行版无关；chroot 内再用目标系统自己的工具写成品源——Arch 用 `reflector`、Manjaro 用 `pacman-mirrors`（见 `rank_mirrors_in_chroot()`）。地区通过 `make customize` 的 `MIRROR_REGION` 传给 chroot 内那一步（`all` = 不限地区）。`MIRROR_RANK=0` 可整体关闭测速。
- **`reflector` / `pacman-mirrors` 可能没预装**：两个 profile 的包清单都不含测速工具（避免包名写错让 pacstrap 直接失败），chroot 内测速步骤会先 `pacman -Sy --noconfirm --needed <工具>` 按需安装；宿主若没有 `curl`，pacstrap 前那次测速会跳过并保留原 mirrorlist，不阻断构建。任一步测速失败都只是警告 + 沿用现有源，不会让 make 失败。
- **`pacman-mirrors: error: argument -f/--fasttrack: not allowed with argument -c/--country`**：当前 `pacman-mirrors` 里 `--fasttrack` 与 `--country` 互斥（前者会覆盖 `--method`）。想"按地区测速"要用 `pacman-mirrors --method rank --country <地区>`（`rank` = 按响应时间排序）；不限地区用 `pacman-mirrors --method rank`。脚本已按此修正。若 chroot 内无外网 DNS（`ping.manjaro.org` 解析失败），pacman-mirrors 会打印 `Mirror ranking is not available` 并自动降级为 `random` 方法，仍能按 `--country` 生成对应国家的 mirrorlist——这是可接受的兜底，不阻断构建（有网的 CI 环境会走 rank 实测）。

- **切 Manjaro 分支不能只改 mirrorlist 第一行**：Manjaro 官方三个分支 `stable` / `testing` / `unstable`（另有不推荐的 `stable-staging`），包按 `unstable → testing → stable` 流动，路径 `/manjaro/<branch>/$repo/$arch`（官方镜像那行是 `/<branch>/`，少一层 `/manjaro/`，别漏）。三个环节都得换分支否则混源：① pacstrap 引导 mirrorlist（`manjaro_mirrorlist_path()` 从 profile 派生）；② 装进 rootfs 的 mirrorlist；③ chroot 内 `pacman-mirrors` 测速——它默认按 `/etc/pacman-mirrors.conf` 的 `Branch = stable` 重建，会把前两步的分支改回 stable，所以脚本先 `pacman-mirrors --api --set-branch <branch>` 锁定、生成后 sed 兜底替换路径段，并在 `apply_mods` 里 `sync_manjaro_branch()` 保证复用 rootfs / `MIRROR_RANK=0` 时分支仍正确。分支由 `make customize` 选 manjaro 后的菜单写入 `args.sh` 的 `MANJARO_BRANCH`（选 arch 则无此菜单，Arch 没有分支概念）。切到 testing/unstable 后升级用 `pacman -Syuu`（可能有包需降级），`linux-meta` 内核版本也会变，属正常。

- **Manjaro 构建的三个包名/引导坑**（`profiles/manjaro/` 与 archlinux 的关键差异，改包清单前必看）：
  1. **没有裸 `linux` 包**：Manjaro stable 内核是版本化命名（`linux-meta` 跟踪当前 stable，或 `linux618` 等），Arch 式的 `linux` 会 `target not found`。profile 用 `linux-meta`；`build.sh` 的 `inject_archiso_hooks()` 按 rootfs 里实际装上的 `/usr/lib/modules/<ver>` 与 `/boot/vmlinuz-*` 动态生成 `archiso.preset`（覆盖 overlay 里写死 `vmlinuz-linux` 的版本），否则 `mkinitcpio -p archiso` 找不到内核。`copy_kernel()` 用 `find -name 'vmlinuz*'` 通配，兼容版本化文件名。
  2. **manjaro 源没有 `archiso` / `mkinitcpio-archiso`**：这两个包只在 Arch `extra`，但自研体系启动 Live 依赖 `archiso` mkinitcpio hook。`build.sh` 的 `inject_archiso_hooks()` 从 **Arch 构建宿主**的 `/usr/lib/initcpio/{hooks,install}/archiso*` 复制到 rootfs（通用 initramfs 脚本，用户不可见），因此宿主需 `make bootstrap` 装的 `archiso` 包。系统包仍 100% 是 Manjaro 的，不混装。
  3. **签名需要两个 keyring**：Manjaro 包由 `archlinux-keyring` + `manjaro-keyring` 共同建立信任。profile 两个包都列；pacstrap 阶段临时 conf 放宽 SigLevel（此时目标 keyring 还不存在），pacstrap 后 `setup_manjaro_keyring()` 在 chroot 内 `rm -rf /etc/pacman.d/gnupg` → `pacman-key --init` → `pacman-key --populate archlinux manjaro` 重建信任链，最终 rootfs 恢复 profile 原版严格签名配置。
  4. **pacstrap 报 `signature from "Mark Wagie ..." is unknown trust` / `invalid or corrupted package (PGP signature)`，还带 `Do you want to delete it? [Y/n]` 交互提示**：pacstrap 是以**宿主**身份跑 pacman（`--root` 指向 target，但签名验证用宿主的 `/etc/pacman.d/gnupg`），Arch 宿主没有 Manjaro 签名者的密钥，`PackageOptional` 挡不住——只要缓存里有 `.sig` 且校验失败就拒绝该包。引导阶段必须用 `SigLevel = Never` 才彻底跳过验证（`make_bootstrap_conf()` 与 local-cache sed 两处 manjaro 分支都已改；arch 分支仍用 PackageOptional）。`setup_manjaro_keyring()` 在 pacstrap **之后**才在 chroot 内建信任链，所以帮不到 pacstrap 本身。这只影响引导期下载校验；成品 rootfs 恢复原版严格 `Required DatabaseOptional` 且 keyring 已 populate，签名验证正常。

- **`pacstrap` 报 `unable to satisfy dependency 'pacman' required by archlinux-keyring`（连带 `base` / `manjaro-keyring` / `manjaro-system` 一串断裂），但镜像能连、db 也能下载**：这是**复用的 rootfs 里 pacman 数据库陈旧**，不是包名写错。`pacstrap` 内部是 `pacman -Sy`（不是 `-Syy`），只要本地 `.db` 的 mtime 看着新（HTTP 304 not modified）就跳过重下。真实案例：旧的 `extra.db` 没有 `python-npyscreen` → `pacman-mirrors` 解析不出 → 它 provides 的 `pacman-mirrorlist` 消失 → `pacman` 装不上 → 依赖链整体崩塌。三个 db 时间戳不一致（core/extra/multilib 分属不同日期）就是信号。判断法：用最新镜像 db 跑 `pacman -Sp <包清单>`，能解析通过就坐实是陈旧 db。**脚本已自动处理**：`build_rootfs()` 在 pacstrap 前删除 rootfs 的 `sync/*.db` 及项目缓存里残留的 db，强制重新同步（等价 `pacman -Syy`），全新 rootfs 无文件可删属 no-op。
- **官方 Manjaro ISO profile 不能直接拿来用**：现行官方仓库在 `https://code.manjaro.org/profiles/iso-profiles`（Forgejo，旧 `gitlab.manjaro.org/.../iso-profiles` 已归档、时常 502；GitHub 只有第三方镜像，官方不推荐）。但官方 profile 是 `buildiso`（manjaro-tools-iso）+ `profile.conf` + `Packages-Root/Desktop/Live/Mhwd` + 四层 sfs（root/desktop/live/mhwd）+ Calamares 的另一套体系，与本项目自研的单层 `airootfs.sfs` + `make chroot`/`mods`/`make iso` 工作流不兼容，所以本项目只借鉴其**包名与镜像地址**，不搬其构建工具。

- **从 Windows 共享目录（假设你的路径为 `/mnt/D/arch-mini`）在 Linux 虚拟机里 `make`，`pacstrap` 报所有包 `target not found: base` / `base-devel` / `linux`…**：不是软件源问题，是 CRLF 行尾污染。`profiles/*/packages.x86_64` 每行实际是 `base\r`，`grep -vE` 读出的包名带回车符，pacman 自然找不到。原 `fix-perms` 只归一化 `*.sh`，已扩展为同时处理 `packages.*`、`bootstrap_packages.*`、`*.conf`、`*.preset` 等数据文件，所以重跑 `make` 会自动修复；旧版本可手动 `sed -i 's/\r$//' profiles/*/packages.* ...`。排查时用 `od -c` 看字节最可靠（`grep -q $'\r'` 在部分 shell 下会假阴性）。
- **`Moved N cached package(s) out of rootfs into pacman-cache` 打印了，但 `pacman-cache/pkg` 却是空的**：不是 seed/bind 失败，是 `mods/99-cleanup-mod/install.sh` 在 chroot 里执行 `pacman -Scc` + `rm -rf /var/cache/pacman/pkg/*` 时，宿主的 `pacman-cache` 已经 bind 到 `/var/cache/pacman`，于是把刚搬进去的持久化缓存一起删了。判断方法：在 chroot 内 `mount | grep pacman` 若看到 `/dev/sdb on /var/cache/pacman`，就说明该路径是 bind 挂载、不能清。修法是给这两条清理命令加 `mountpoint -q /var/cache/pacman ||` 前缀（已改进脚本，CI 未 bind 时仍会正常清理以缩小 ISO）。**缓存被删空后 `make chroot` 复用 rootfs 不会重新下载**；要重新填充需跑 `make current`（重新 `build_rootfs` → `pacstrap`）。`[ OK ] Moved 452 ...` 这条日志只说明搬运发生过，不能证明缓存还在，最终以宿主终端 `ls pacman-cache/pkg | wc -l` 为准。
- **手动 chroot 装 lightdm 后服务秒退（`status=1` / `start-limit-hit`）：缺运行时目录**。同一个 `pacstrap` 根因的另一面——`systemd` 的 tmpfiles.d 没跑，lightdm 包带的 `/usr/lib/tmpfiles.d/lightdm.conf` 没被应用，三个目录不会自动建：

  | 目录 | 用途 | 缺失时报错 |
  |---|---|---|
  | `/var/lib/lightdm` | lightdm 用户的 HOME | `Error writing X authority: /var/lib/lightdm/.Xauthority: No such file or directory`（**最易漏，是 greeter 秒退的真凶**） |
  | `/var/lib/lightdm-data` | 用户数据 | `Could not create/enumerate user data directory /var/lib/lightdm-data` |
  | `/var/cache/lightdm` | 缓存 | （通常不致命） |

  **新 ISO 已内置修复**：`mods/01-base-mod/install.sh` 在建 rootfs 时幂等预建 lightdm 用户和这三个目录，无论 lightdm 是构建时装还是后续在 chroot 手动装都不会再踩。**旧系统/旧 ISO 的补救**（在出问题的系统里以 root 执行）：

  ```bash
  install -d -o lightdm -g lightdm -m 0700 /var/lib/lightdm
  install -d -o lightdm -g lightdm -m 0755 /var/lib/lightdm-data
  install -d -o lightdm -g lightdm -m 0755 /var/cache/lightdm
  systemctl reset-failed lightdm.service
  systemctl restart lightdm.service
  ```

  排查要点：**`journalctl -u lightdm.service` 只看得到主进程**（只有 `session opened` 后 `status=1`），greeter 真因在 `/var/log/lightdm/seat0-greeter.log`，或用 `systemctl stop lightdm.service && timeout 10 lightdm --debug` 前台看。`NoSuchSession: No session 'cN' known` 是 greeter 秒退的连带噪音，目录建好后自行消失，**不要**去改 PAM/logind（`system-login` 里已有 `pam_systemd.so`）。完整版见 [xfce-installation.zh-CN.md](xfce-installation.zh-CN.md) 第 7.1 节。
- Live 的 **liveuser 是空密码**（开机由 `create-liveuser.service` 建立，用于自动登录），所以 `pam_unix.so` 必须带 `nullok` 才会接受空密码，否则 liveuser 即使密码正确也 `Login incorrect`。注意 **root 不是空密码**：`01-base-mod` 先 `passwd -d root` 清掉密码（仅为了让 console 免密登录生效），紧接着 `02-ssh-mod` 用 `chpasswd` 设为 `root`（mods 按 01→02→99 顺序执行，最终值是 `root`），否则 sshd 会拒绝空密码登录。`nullok` 是为 liveuser 保留的，不要因为"root 有密码"就删掉。
- Arch 的中文 locale 由 `glibc` 自带，编辑 `/etc/locale.gen` 打开 `zh_CN.UTF-8 UTF-8` 后 `locale-gen` 即可；**不要**照搬 Fedora 的 `langpacks-zh_CN`（那是 Fedora 包名，Arch 里装不上）。
- 包缓存（**仅本地构建**）：`KEEP_DOWNLOADED_PKGS=1`（默认）时，`build.sh` 把项目 `./pacman-cache` **整体** bind mount 到 chroot 的 `/var/cache/pacman`（不是只挂 `pkg/`），pacstrap 用临时 conf 把 `CacheDir`/`SignatureDir` 之外的包缓存指向 `pacman-cache/pkg`，chroot 内 `pacman -S` 下载的包直接落在外置目录。效果：每次 chroot 都挂回同一份缓存、系统以为包已下载、跨轮复用；硬盘上只存一份；`mksquashfs` 用 `-e var/cache/pacman` 把缓存排除出 `airootfs.sfs`，不会打进 ISO。`make clean` 不删缓存。CI 设 `CI=1`，走原始 `-c` 宿主缓存行为，runner 是临时的所以每轮全新下载。删除 rootfs 前必须先卸载该 bind mount（`build.sh` 与 `clean_all.sh` 的卸载列表同时含 `pacman/` 与 `pkg/` 两个挂载点），否则会破坏本地缓存。
  - **缓存被"搬空/自删"的坑（曾把两个目录都清空）**：`seed_pacman_cache()` 负责把手动 chroot 装包时落在 rootfs `var/cache/pacman/pkg` 的包搬进外置缓存，只留一份。若上一阶段 chroot 挂载没卸干净（日志里出现多行 `mount: (hint) your fstab has been modified, but systemd still uses the old version` 即是信号），再次进入时 rootfs 里的 `pkg` **其实就是外置缓存本身**（bind 叠加）。此时旧版逻辑用 `cp -n "$f" "$dst"` 把包"复制"到自己——而 **`cp -n` 在目标已存在、跳过复制时仍返回 0**，脚本误判成功，紧接着 `rm -f` 就把每个包删掉，等于自我清空。已修：`seed_pacman_cache()` 进入时先用 `mountpoint -q` 检测 `var/cache/pacman`/`pkg` 挂载，再用 `stat -c '%d:%i'` 比较源/目标 inode，同目录直接跳过；逐文件搬运时同样比对 inode，只有不同 inode 才删源文件。`migrate_legacy_cache()`（把旧版散落在 `pacman-cache/` 根目录的包收进 `pkg/`）也加了同样的 inode 保护。**结论：`cp -n` 的返回码不能用来判断是否真的复制成功，判断删除前必须比 inode。** 现象是明明下载了几百 MB，下一阶段缓存目录却变空；不要误判为网络问题或下载失败。
  - **网络抖动导致整笔回滚**：profile 的 `pacman.conf` 是 `SigLevel = Required DatabaseOptional`，镜像超时一个 `.sig` 就会 `failed to commit transaction (download library error)` 并回滚，已下载的包看似白下。已修两处：pacstrap 加失败重试（默认 3 次，`args.sh` 的 `PACSTRAP_RETRIES` 可配，缓存里的包不重下、只补失败文件）；构建用的**临时 conf** 把包签名放宽为 `DatabaseOptional PackageOptional`，签完名后把 profile 原版严格配置还原进 rootfs，所以最终系统仍是正常验签的。旧缓存文件会自动从 `pacman-cache/` 根目录迁进 `pkg/` 供复用。
- **跨宿主构建（Arch 机器建好 rootfs → Ubuntu 机器接着定制并打包 ISO）**：只有"新建 rootfs"才强制 Arch 宿主。`makefile` 的 `bootstrap` 只在 Arch/Manjaro 通过，但 `make chroot` / `make iso` 只依赖 `fix-perms`、不经过 `bootstrap`。工具检查按阶段拆分：`check_config()` 只校验 profile 文件（与宿主无关）；`check_rootfs_tools()` 只检查 `pacstrap`，仅新建 rootfs 时调用（其宿主 keyring/mirrorlist 默认行为是 Arch 专属）；`check_iso_tools()` 检查 `mksquashfs`/`xorriso`/`mkfs.fat`/`mcopy`，打包时调用，这些都是跨发行版通用工具。`mkinitcpio` **不需要宿主安装**——`build_initramfs()` 在 chroot 内调用 rootfs 自带的副本。`build.sh --chroot` 用 `rootfs_ready()`（判断 `$BUILD_ROOT/usr/lib/modules`）分支：已存在则只 `mkdir -p "$PACMAN_CACHE_DIR"` 后直接 `apply_mods`+`enter_chroot`；不存在才 `check_rootfs_tools`+`build_rootfs`。**`make iso` 不强制 Arch 宿主**，Ubuntu 上装 `squashfs-tools xorriso dosfstools mtools`（EFI 另需 `grub-efi-amd64-bin` 提供 x86_64-efi 模块，缺失则跳过 EFI、BIOS 仍可用）即可。搬运目录时带上 `new_building_os/` 与 `pacman-cache/`，并确认上次 chroot 已正常 `exit`、挂载已卸载。
- **`isolinux.bin` 的宿主路径因发行版而异**：profile 只带 `syslinux.cfg`、不带 BIOS 引导二进制。Arch 在 `/usr/lib/syslinux/bios/`，Ubuntu 则 `isolinux.bin` 在 `/usr/lib/ISOLINUX/`、`.c32` 模块在 `/usr/lib/syslinux/modules/bios/`。`pack_iso()` 现按 `/usr/lib/syslinux/bios` → `/usr/lib/ISOLINUX` → `/usr/lib/syslinux/modules/bios` → `/usr/share/syslinux` 顺序逐文件查找并复制。**不要改回只查单一 Arch 路径**：`-b syslinux/isolinux.bin` 是无条件参数，找不到会让 xorriso 失败，现在会给出明确报错而不是静默跳过。
- **离线安装到磁盘**：两个 profile 的 `packages.x86_64` 都预装了 `grub` + `efibootmgr`，所以最终 ISO 的 `airootfs.sfs` 自带 `grub-install` / `grub-mkconfig`，`test/install-iso-to-disk.sh` 无需 `pacman` 联网即可把系统装到磁盘（去掉 archiso hook、重建 initramfs、装 UEFI GRUB）。**不要删这两个包**，否则安装时只能联网现装，且 rootfs 里 `/etc/resolv.conf` 是指向 `/run/systemd/resolve/stub-resolv.conf` 的软链、chroot 里没跑 systemd-resolved，直接 `>` 写 nameserver 会跟随软链写到不存在的目录，导致 `pacman` 报 `Could not resolve host`。ISO 自带的 `BOOTX64.EFI` 是 `grub-mkstandalone` 生成的独立引导镜像，内嵌配置靠 `/boot/<ISO_UUID>.uuid` 标记找 ISO 卷、加载的是 `/arch/boot/x86_64/vmlinuz` + `copytoram` 等 Live 参数，**不能**直接拿来引导装好的 ext4 磁盘系统。
- **装好的 VDI 在 VirtualBox 里 `BdsDxe: failed to load Boot0001 "UEFI VBOX HARDDISK ..." Not Found`**：根因是 GRUB 没装到固件能自动发现的 fallback 路径。原来 `grub-install --bootloader-id=arch-mini --no-nvram` 只写 `EFI/arch-mini/grubx64.efi`，而 `--no-nvram` 不注册固件启动项；VBox（及多数 UEFI 固件）在无 NVRAM 项时只扫 `EFI/BOOT/BOOTX64.EFI`，找不到即报错。已改为 `grub-install ... --removable`，把引导器装到 `EFI/BOOT/BOOTX64.EFI` 且不碰宿主固件 NVRAM（适合经 nbd 在宿主机制作、再搬进虚拟机的镜像），脚本还会校验该文件确实存在；并补建 `EFI/BOOT/grub.cfg`（`search --file /boot/grub/grub.cfg` + `configfile`），防止只有引导器、没有 EFI 侧配置而掉进 `grub rescue>`。

  **给已装好的旧镜像打补丁（无需重装，已实测可启动）**——在 Ubuntu 宿主上经 nbd 操作：

  ```bash
  sudo qemu-nbd -c /dev/nbd0 /绝对路径/disk.vdi   # 不带 -N；路径必须是绝对路径
  lsblk /dev/nbd0                                  # 确认出现 nbd0p1 / nbd0p2
  sudo mkdir -p /mnt/efi                           # 挂载点必须先建，否则 mount 报「挂载点不存在」
  sudo mount /dev/nbd0p1 /mnt/efi
  sudo mkdir -p /mnt/efi/EFI/BOOT
  sudo cp /mnt/efi/EFI/arch-mini/grubx64.efi /mnt/efi/EFI/BOOT/BOOTX64.EFI
  # 关键：EFI 分区里通常只有 grubx64.efi、没有 EFI 侧 grub.cfg，必须补，否则进 grub rescue>
  sudo tee /mnt/efi/EFI/BOOT/grub.cfg >/dev/null <<'EOF'
  search --no-floppy --file --set=root /boot/grub/grub.cfg
  set prefix=($root)/boot/grub
  configfile $prefix/grub.cfg
  EOF
  sudo umount /mnt/efi
  sudo qemu-nbd -d /dev/nbd0
  ```

  三个次生坑（照抄命令也踩过）：① `mount` 前没有 `/mnt/efi` 目录 → 报「挂载点不存在」，后面 cp/umount 连锁失败；② `qemu-nbd -c` 的路径写成相对路径（如 `mnt/D/temp.vdi`，缺开头 `/`；假设你的路径为 `/mnt/D`）→ 报 `Failed to blk_new_open ... No such file or directory`，且 Linux 路径大小写敏感，`/mnt/D` 与 `/mnt/d` 不同；③ 只复制 `BOOTX64.EFI` 不够——`grubx64.efi` 内嵌的 prefix 指向 EFI 侧配置，缺 `grub.cfg` 会掉 `grub rescue>`。补配置前先挂根分区确认 `/boot/grub/grub.cfg` 存在（`sudo mount /dev/nbd0p2 /mnt/archroot && ls /mnt/archroot/boot/grub/grub.cfg`）；若不存在说明上次安装没跑完 `grub-mkconfig`，补丁救不回，只能用新版脚本重装。

## D. ISO 打包与启动

- 唯一打包点是 `make iso`（`build.sh --iso`）；只跑 `make chroot` 不会更新 ISO。
- initramfs 必须在 mods 完成后用 `mkinitcpio -p archiso` 重建，`HOOKS` 含 `archiso`，否则启动时找不到 squashfs。
- **VBox 启动日志停在 `[FAILED] Failed to start Switch Root`、随后提示 `Cannot open access to console, the root account is locked`**：先看 initramfs 是 busybox 还是 systemd。截图里出现 `Started Journal Service` / `Starting Rule-based Manager for Device Events and Files` / `Stopped target Switch Root` 这类 `[ OK ]` 服务日志，说明用的是 **systemd initrd**（`HOOKS` 含 `systemd`）。`archiso` 是 **busybox init 的运行时 hook**：它的 `run_hook()` 只设置 `mount_handler="archiso_mount_handler"`，由 busybox `/init` 调用去挂载 ISO 与 overlay 到 `/new_root`；systemd initrd 根本不执行运行时 hook，`/new_root`/`/sysroot` 没被准备好，`initrd-switch-root.service` 必然失败。`root account is locked` 只是随后进不了 initrd 救援 shell 的表象，不是 `passwd`/PAM 问题。修复方向是让 Live initramfs 保持 `HOOKS=(base udev ... block filesystems ... archiso)`，**不要**把 `udev`/`base` 换成 `systemd`。已复用的旧 rootfs 可能带着发行版默认或早期构建遗留的 `mkinitcpio.conf`，因此 `build.sh` 现在在每次打包 ISO 前用当前 profile 的 `mkinitcpio.conf` 覆盖 rootfs 里的同名文件，并按实际内核重建 `archiso.preset`；想保留自定义 initramfs 配置请改 `profiles/<distro>/airootfs/etc/mkinitcpio.conf`，不要只改 chroot 里的副本。判定构建是否修好：日志应出现 `Running build hook: [udev]` 与 `Running build hook: [archiso]`，**不应**出现 `Running build hook: [systemd]`；启动时应看到 busybox 风格的 `:: Mounting ...`，而不是 systemd 的 `[ OK ] Started ...` 序列。
  - **构建日志正确 ≠ ISO 里就是那个 initramfs（实测二次踩坑）**：`copy_kernel()` 曾用 `find /boot -name 'initramfs*img' | head -1` 取文件。Manjaro rootfs 的 `/boot` 同时有 pacstrap 自带的 `initramfs-7.3-x86_64.img`（systemd initrd，25,392,661 字节 / md5 `564040…`）和 `mkinitcpio -p archiso` 刚生成的 `initramfs-linux.img`（busybox + archiso，21,762,136 字节 / md5 `b0a35c…`）；按字典序 `7` < `l`，`head -1` 把前者打进了 ISO，GRUB/syslinux 又都指向这个 `initramfs.img`，所以 VBox 里仍是 Switch Root 失败。现改为从 `archiso.preset` 的 `ALL_kver` / `default_image` 精确读取路径，`write_archiso_preset()` 也按 `vmlinuz-<kver>` / `vmlinuz-linux` 精确定位内核。**判定方法**：`md5sum new_building_os/boot/initramfs-linux.img` 与 `md5sum work/iso-root/arch/boot/x86_64/initramfs.img` 必须一致；`lsinitcpio` 该镜像应含 `hooks/archiso`、不含 `initrd-switch-root`。
- `build.sh` 从 rootfs 的 `/usr/lib/modules` 推断内核版本；`write_archiso_preset()` 优先用 `vmlinuz-<kver>` / `vmlinuz-linux` 精确定位内核，`copy_kernel()` 只按 preset 的 `ALL_kver` / `default_image` 复制内核与 initramfs，不再用 `find | head -1` 猜文件（详见上方 Switch Root 条目）；两者缺失会直接失败。
- **内核/initramfs 的 ISO 内路径必须是 `$INSTALL_DIR/boot/$ARCH/`（即 `arch/boot/x86_64/`）**：grub/syslinux 模板写的是 `/%INSTALL_DIR%/boot/%ARCH%/vmlinuz` 与 `.../initramfs.img`。曾把内核复制到 `boot/$ARCH/`（少 `arch/` 前缀），VirtualBox 里 GRUB 报 `file '/arch/boot/x86_64/vmlinuz' not found` + `you need to load the kernel first`。`copy_kernel()` 的目标路径与 `prepare_iso_dirs()` 的 mkdir 都必须用 `$INSTALL_DIR/boot/$TARGET_ARCH`；Eltorito 的 `efiboot.img` 则仍在 `boot/$ARCH/`，与内核路径无关。
- **EFI 版 GRUB 必须两段式引导（`search --set=root` + `configfile`）**：`BOOTX64.EFI`（grub-mkstandalone）若直接内嵌菜单 cfg，EFI 启动时 GRUB 的 `root` 停在 EFI 分区，加载 ISO 主分区上的内核会失败——现象是 GRUB 菜单能显示，但选内核报 `file '.../vmlinuz' not found`，无论路径写 `/arch/boot/x86_64` 还是 `/boot/x86_64` 都找不到。现按官方 archiso 做法：`build_efi_binary()` 生成 `/boot/<uuid>.uuid` 标记文件，内嵌的 stub cfg 从 `cmdpath` 取 hint、`search --no-floppy --set=archiso_device --file <uuid> --hint`，再 `set root` + `configfile (...)/boot/grub/grub.cfg`；真正的菜单 cfg 仍落在 ISO 的 `/boot/grub/grub.cfg`。只改内核路径前缀无法解决此问题，不要回退成直接内嵌菜单。
- **内核参数用 `archisosearchuuid`，不用 `archisolabel`**：新版 mkinitcpio-archiso 下，救援 shell 里 `/dev/disk/by-label/` 目录可能根本不存在、`blkid` 也不在，导致 `archisolabel=ARCH_MINI` 找不到卷，卡在 `device '/dev/disk/by-label/ARCH_MINI' not found` 并落入 `[rootfs ~]#` 救援 shell（`hostname: not found`）。官方已改用 `archisosearchuuid=<uuid>` + ISO 上的 `/boot/<uuid>.uuid` 标记文件。本项目：`render_bootloader()` 替换模板的 `%ARCHISO_UUID%`，两个 profile 的 grub/syslinux 内核行都写 `archisosearchuuid=%ARCHISO_UUID%`，EFI stub 用同一个 `$ISO_UUID` 生成标记文件——三处必须一致。BIOS/syslinux 同样受益。
  - **关键：UUID 必须等于 ISO 的实际 fs-uuid，否则仍失败**。曾改用 `date`（本地时区）生成 UUID，结果内核等 `/dev/disk/by-uuid/<旧ISO_UUID>` 却报 `Device not found`，因为 xorriso 按当前 UTC 时间给卷打 uuid，两者对不上。ISO 9660 的 fs-uuid 来自卷创建时间，`libisofs`/xorriso 在环境变量 `SOURCE_DATE_EPOCH` 存在时用它。现按官方：`build.sh` 设 `SOURCE_DATE_EPOCH`（默认当前 epoch）并 `export`，`ISO_UUID` 用 `TZ=UTC printf '%(%F-%H-%M-%S-00)T' "$SOURCE_DATE_EPOCH"` 从**同一 epoch** 派生（格式与官方 mkarchiso 第 1753 行一致）。**不要**用本地 `date` 或独立 `uuidgen` 生成这个值；手动指定 `ISO_UUID` 覆盖时也要保证与卷时间一致。
- **initramfs 必须显式包含存储/光驱驱动**：构建在 Docker 容器里进行，`autodetect` 只能看到构建宿主的设备，无法为 VBox/QEMU/Hyper-V 的虚拟光驱挑模块。现场证据：救援 shell 里 `lsblk` 无输出、`/dev/sr*` 与 `/dev/sd*` 都不存在，`mount -r /dev/sr0 /m` 报 `can't find in /etc/fstab`；于是 archiso hook 先等 `by-uuid` 10 秒失败，再因没有任何 rom/part 候选设备而跳过 `/boot/<uuid>.uuid` 标记文件搜索，最终落入 `[rootfs ~]#`。**Hyper-V 专项**：同一 ISO 在 VBox 能引导、在 Hyper-V（尤其 Gen 2 UEFI，虚拟 DVD 走合成 SCSI）却在 `Waiting 10 seconds for device /dev/disk/by-uuid/<ISO_UUID>` 后落到 `rootfs ~#`，就是 initramfs 缺 Hyper-V 合成存储驱动；`tdx: TDX not supported by the host platform` 只是无关提示。两个 profile 的 `airootfs/etc/mkinitcpio.conf` 现显式列出 `hv_vmbus hv_storvsc hv_netvsc sr_mod cdrom sd_mod libata ahci ata_piix ata_generic mptspi mptsas usb_storage uas xhci_hcd ehci_hcd ohci_hcd uhci_hcd virtio_blk virtio_pci virtio_scsi nvme`（`hv_vmbus` 必须排在最前，其余 hv_* 模块依赖它）；不要删回 `MODULES=()`。也**不要加入 `hv_blkvsc`**：7.3.x 内核（Arch `7.3.11-arch1-2`、Manjaro `7.3.11-2-MANJARO`）并未编译该模块，`mkinitcpio` 会报 `ERROR: module not found: 'hv_blkvsc'` 并中断 `make iso`；Hyper-V 合成 DVD/磁盘实际由 `hv_storvsc` 提供，可用 `find /usr/lib/modules -name 'hv_*.ko*'` 核对实际模块名。改完只需 `make iso` 即可生效，因为 `build_initramfs()` 每次都会用 profile 的配置覆盖 rootfs 并重建 initramfs。
- **Live 的 CoW 可写层默认只有 256M，装 XFCE/大包会空间不足**：archiso 把 overlay 可写层挂在 `/run/archiso/cowspace`（tmpfs），大小由内核参数 `cow_spacesize=` 控制，**官方默认写死 `256M`，与物理内存无关**（即使宿主分配较大内存，例如假设为 24 GB，`df -h /` 仍只有 256M、可用约 109M）。pacman 装 `xfce4` + 字体（解压后数百 MB）会中止。**ArchWiki 推荐内存充足的系统设为 `cow_spacesize=4G`**。本项目按推荐值在 `args.sh` 定义 `KERNEL_PARAMS=cow_spacesize=4G`（可用环境变量覆盖），由 `render_bootloader()` 替换模板的 `%KERNEL_PARAMS%`，一处生效于所有 grub/syslinux 菜单。启动时临时改法：GRUB 按 `e` 在内核行加 `cow_spacesize=2G`；进系统后也可 `mount -o remount,size=4G /run/archiso/cowspace`。**已实测验证**：改为 `cow_spacesize=4G` 后，`xfce4` + 字体安装成功，XFCE 4.20 正常进入桌面，文件管理器显示根分区容量 4.0 GiB（装完桌面占约 1 GiB / 24%）。详见 [xfce-installation.zh-CN.md](xfce-installation.zh-CN.md)。
- **Live 网络自动配置**：只 `systemctl enable systemd-networkd.service` 不够——没有 `.network` 文件它不会分配地址。现由 `mods/01-base-mod/install.sh` 写 `/etc/systemd/network/20-wired.network`（`Name=en* eth*`、`DHCP=yes`、`IPv6AcceptRA=yes`）并 enable `systemd-resolved.service`；`build.sh` 的 `cleanup_before_export()` 把 `/etc/resolv.conf` 固定为指向 `/run/systemd/resolve/stub-resolv.conf` 的软链，不再留下坏链。这样 VBox NAT 下开机即自动拿到 IP 和 DNS，不用手动 `ip addr add` / `echo nameserver`。`dhcpcd` 包虽在清单里，但这套流程用的是 networkd 内置 DHCP 客户端，不依赖 `dhcpcd` 可执行文件。
- GRUB/syslinux 配置由 profile 提供（缺省回退到 `/usr/share/archiso/configs/releng/`），`%*` 模板变量由 `profiledef.sh` 替换；EFI 用 `grub-mkstandalone` 生成内嵌配置的 `BOOTX64.EFI`。
- xorriso 生成 BIOS + EFI 双引导混合 ISO 并设置 `-isohybrid-gpt-basdat`；修改引导参数时两个配置都要改。

## E. GitHub Actions

- `build-arch-iso.yml` 在 `ubuntu-latest` 上用 `docker run --privileged` 启动 `archlinux:base` 容器：chroot 挂载与 ISO 打包需要 `CAP_SYS_ADMIN`。
- 容器内创建普通用户 `builder`（免密 sudo），把工作区挂到 `/workspace`，`chown -R builder:builder`，再以 `builder` 执行 `build.sh`。
- 宿主依赖需在容器初始化时自行安装完整清单（见 workflow）；与 `make bootstrap` 的 `DEPS` 保持一致，改依赖时两处都要更新。
- 成功标记不需要写文件（与 fedora-Mini 不同）：本 workflow 直接以 `build.sh` 退出码判定。
- 上传步骤用 `if: always()` + `if-no-files-found: warn`，失败时仍拿到 ISO/日志；产物仅保留 1 天。

## F. 包名与工具参数坑

以下均为实测/CI 报错后核对官方文档确认的，改回错误写法会让构建再次失败：

- **`whiptail` 不是 Arch 包名**：Arch 官方仓库没有名为 `whiptail` 的包，`whiptail` 命令由 `libnewt` 提供（`usr/bin/whiptail`）。宿主依赖（`makefile` 的 `DEPS`、CI 容器初始化）和 ISO 包列表（`packages.<arch>`）都必须写 `libnewt`；脚本里的命令调用和 `command -v whiptail` 保持不变。
- **`pacstrap` 没有 `-d` 参数**：官方手册里只有 `-C`（指定 pacman.conf）、`-c`（用宿主缓存）、`-K`（初始化目标 keyring）、`-G`/`-M`（不复制宿主 keyring/mirrorlist）等。误用 `-d` 会直接报错。本项目本地构建用 `-C <临时 conf> "$BUILD_ROOT"`（该 conf 把 `CacheDir` 改为 `./pacman-cache/`，**不加 `-c`**，否则会强制走宿主缓存、绕过项目缓存）；CI 设 `CI=1` 时仍用 `-C "$PACMAN_CONF" -c "$BUILD_ROOT"`。两种模式都保持默认行为把宿主 keyring/mirrorlist 复制进目标（profile 的 pacman.conf 用 `Include=/etc/pacman.d/mirrorlist`）。
- **mkinitcpio preset 格式**：`/etc/mkinitcpio.d/archiso.preset` 必须用 `PRESETS=('default')` + `ALL_config` + `ALL_kver` + `default_image`。写成 `PRESET_CONFIG` / `PRESET_IMAGE` 这类变量名 `mkinitcpio -p archiso` 不认，不会生成 initramfs。`archiso` hook 由 `mkinitcpio-archiso` 包提供（官方 issue #30 要求与 mkinitcpio 一并列入包清单）。
- **EFI Eltorito 镜像必须按 payload 动态算大小 + `mkfs.fat`**：`grub-mkstandalone` 会把 `grub.cfg` 和模块嵌入 `BOOTX64.EFI`，体积会随配置增长。固定 `truncate -s 8M/16M` + `mformat` + `mcopy` 在 CI 上仍报过 `Disk full`（不是宿主磁盘满），所以已废弃。现按官方 archiso `_make_efibootimg()` 做法：`du -bcs` 按实际文件算字节、加 8 MiB 余量、向上取整到 MiB，用 `mkfs.fat -C -n ARCHISO_EFI <img> <KiB>` 创建（≥36 MiB 才加 `-F 32`），再 `mcopy -s EFI ::`。宿主依赖 `dosfstools` 提供 `mkfs.fat`（`makefile` 的 `DEPS` 与 CI 容器初始化都已含）。官方注释也说明 `mformat` 镜像在部分固件有兼容问题，不要回退到 mformat。
- **`profiledef.sh` 关联数组必须显式 `declare -A`**：`file_permissions=(["/etc/shadow"]="0:0:400")` 在 `mkarchiso` 里能跑，是因为它 source 前已 `declare -A`；本项目 `build.sh` 的 `read_profiledef()` 直接 source，不声明就会把字符串 key 当算术下标，报 `arithmetic syntax error: operand expected`。两个 profile 都写成 `declare -A file_permissions=(...)`。
- **`pacman.conf` 必须有 `Architecture = auto`**：用 `-C` 指定自定义 pacman.conf 时，宿主 `/etc/pacman.d/mirrorlist` 里的 `$arch` 无法解析，报 `mirror ... contains the '$arch' variable, but no 'Architecture' is defined`。两个 profile 的 `[options]` 都要加这一行。
- **构建日志要落成文件才能随 artifact 上传**：CI 构建步骤用 `... 2>&1 | tee build.log`，上传步骤（`if: always()`）的 `path` 包含 `build.log`。GitHub Actions 的 bash 带 `-o pipefail`，`tee` 返回 0 不会掩盖 `docker run` 的失败。否则失败时 artifact 里既无 ISO 也无日志，只能点进 step 看原始输出。
- **`mksquashfs` 的 `-Xdict-size` 不能用于 zstd**：默认压缩已改为 xz；zstd 只接受 `-Xcompression-level`，遇到 `-Xdict-size 100%` 会直接 `Unrecognised compressor option` 并退出。`make_squashfs()` 只保留通用的 `-b 1M`，因此 xz/zstd/gzip/lzo 都能用；换压缩算法时也要先确认选项是否被支持。
- **xorriso 报 `Access to file is not allowed` / Grafting failed**：mkinitcpio 用 mktemp 生成 initramfs（mode 0600、root 所有），`copy_kernel()` 又用 `sudo cp` 保留该权限，而 xorriso 以普通 `builder` 用户运行，读不到 `/boot/*/initramfs.img`。`pack_iso()` 调 xorriso 前已加 `sudo chmod -R a+rX "$WORK_DIR/iso-root"` 统一修正可读权限；删掉会在 CI 里复现此错。
- **`pacman-mirrors --api --set-branch` 会挂死构建，别用它锁分支**：manjaro 测速脚本里曾加这行想锁定 testing/unstable 分支，但 `--api` 会去联网拉 `repo.manjaro.org`，网络受限时**无限等待、不报错也不退出**，后面的 `|| true` 只在命令"失败退出"时兜底、卡住时永远到不了，导致 `make chroot` 卡在 `Mount chroot filesystems` 之后动不了（进程卡在 `pacman-mirrors --api --set-branch <branch>`）。分支其实由 `sync_manjaro_branch()` 用本地 sed 改 mirrorlist + `/etc/pacman-mirrors.conf` 就够了，无需联网。已删除该行，并给 `pacman-mirrors --method rank` 套 `timeout 90 ... || true`（它本身也联网探测、可能挂）。**通用教训**：任何联网命令放进构建脚本都要有 `timeout` + `|| true` 兜底，单靠 `|| true` 挡不住"卡住不返回"。
- **日志里几类告警不阻断**：`archlinux-keyring` 安装时的 `There is no secret key available to sign with`、mkinitcpio 的 `failed to detect root filesystem`（`autodetect` hook）、`mksquashfs` 的 `Unrecognised xattr prefix system.posix_acl_*` 都只打印警告；对应步骤仍显示 `[ OK ]`。不要把它们当成构建失败原因。

## G. SSH 与脚本调试

- **`test/install-iso-to-disk.sh` 的 chroot heredoc 里的 `$` 不能照搬**：`<<CHROOT_EOF` 故意不加引号，只为让外层展开 `${KERNEL_PARAMS_EXTRA}`；外层有 `set -u`，正文里其余 `$` 必须写成 `\$`。曾因给 GRUB 配置用的 `$root` / `$prefix` 未转义，报 `行 177: root: 未绑定的变量` 中断（错误行号归到 heredoc 起始命令）；`$tool` 也会被外层循环残留值替换，使 chroot 内的工具校验循环失效。脚本已修并加注释，改这段时别把转义删掉。
- **SSH 密码正确却报 `Permission denied`**：看 `sshd -T` 的**生效值**，不是文件里写了什么。现场 `passwd -S root` 为 `P`、`systemctl is-active sshd` 为 `active`，但生效配置仍是 `PermitRootLogin prohibit-password`，root 密码被拒，Windows 端最后显示 `Permission denied (publickey).`。用无引号短命令修（VBox 控制台逐字输入不会因中文输入法把直引号变弯引号而卡住）：

  ```bash
  sed -i /PermitRootLogin/d /etc/ssh/sshd_config
  echo PermitRootLogin yes >>/etc/ssh/sshd_config
  systemctl restart sshd
  sshd -T | grep -i permitrootlogin    # 必须显示 permitrootlogin yes
  ```

  若仍是 `prohibit-password`，用 `grep -r RootLogin /etc/ssh` 找 `/etc/ssh/sshd_config.d/*.conf` 里的覆盖项，同样删掉。完整判定顺序见 [vbox-ssh-workflow.zh-CN.md](vbox-ssh-workflow.zh-CN.md) 第 2.1 节。
- **VBox 端口以转发规则为准**：文档示例常用 `<主机端口>`（如 2222），请以自己 VBox 里实际配置的端口为准；连错端口会连到别的 SSH 服务，同样报密码错误。host key 每次启动都变是 `mods/99-cleanup-mod` 主动删掉 host key 让每次重新生成的结果，属正常，不是故障。
- **手动 `cp` 进 rootfs 的脚本带 CRLF，bash 报 `set: -\r: 无效的选项`**：仓库里的脚本经 `make fix-perms` 归一化成 LF，但手动从 Windows `cp` 进 `new_building_os/root/` 的脚本没走这一步，行尾仍是 CRLF。在 chroot 里执行时报 `set -\r invalid option`、`$'\r': command not found`、`未预期的记号 $'do\r'` 一串怪错，看着像语法问题其实是行尾。修法：cp 后先 `sed -i 's/\r$//' /root/xxx.sh` 再去 CRLF（命令里 `\r` 前面不要加尾巴空格）。文档"快速安装命令合集"里的 CRLF 提示也是这个原因。
- **整目录同步会冲掉远程 `args.sh` 的自定义值**：用 tar/base64 整目录同步工程到构建机时，`args.sh` 会被本地默认版覆盖（`TARGET_DISTRO` 回 `archlinux`、`MANJARO_BRANCH` 回 `stable`）， despite 远程之前 customize 选过 manjaro/unstable。同步脚本已排除 `pacman-cache`/`new_building_os`/`work`/`dist` 保护构建产物，但**配置文件会被重置**。每次同步后、`make` 之前都要重设目标（或重跑 `make customize`），否则会构建成默认 arch。
- **`calamares-before` 绝不能 `systemctl stop lightdm.service`（点安装后黑屏、目标盘为空）**：Calamares 由桌面启动器经 pkexec 拉起，运行在 lightdm 的 liveuser X 会话内（`app-calamares.slice`）。`calamares-before` 在 `dontChroot: true` 下于 Live 系统执行，一旦停掉 lightdm，X server 关闭、systemd 把整个 `app-calamares.slice` 以 `SIGKILL` 杀掉，安装停在第 10/25 个 job（`shellprocess@before`），unpackfs 从未执行——表现为点"安装"后黑屏、目标分区已挂载但内容为空、无任何 calamares 进程。现场判定：`/home/liveuser/.cache/calamares/session.log` 最后一行是 `Running QList("/bin/sh", "-c", "/usr/local/bin/calamares-before")`，`journalctl` 有 `app-cinnamon-calamares-*.scope: Killing process ... with signal SIGKILL`，`lightdm.service` 以 `status=0/SUCCESS` 停止。修法：只停 `create-liveuser.service`（oneshot，已完成，无副作用），保留 lightdm 与 X 会话；目标系统的开机自启由 chroot 内的 `calamares-final` 负责处理。
- **KPMCore 按 `mkfs.*` 工具过滤文件系统，缺 `dosfstools` 就没有 `fat32`/EFI 分区**：`kpmcore` 把 `dosfstools`（FAT32）、`xfsprogs`、`btrfs-progs`、`f2fs-tools` 列为 optional deps，pacman 默认不装。`pacman -S calamares kpmcore` 后手动分区下拉只剩 ext2/ext3/ext4/swap/LUKS/MINIX，无法创建 EFI 系统分区。`calamares/install.sh` 已显式装齐这些工具并校验 `mkfs.fat`，两个 profile 的 `packages.x86_64` 也预装了 `dosfstools`。
- **`unpackfs` 报"源文件系统 `/run/archiso/bootmnt/arch/boot/x86_64/airootfs.sfs` 不存在"**：早期调研把 squashfs 路径误记为 `/arch/boot/x86_64/airootfs.sfs`，并写进了 `modules/unpackfs.conf`；实际 `build.sh` 的 `make_squashfs` 输出是 `$WORK_DIR/iso-root/$INSTALL_DIR/$TARGET_ARCH/airootfs.sfs`（即 `arch/x86_64/airootfs.sfs`），`arch/boot/x86_64/` 下只有 `vmlinuz` 和 `initramfs.img`。现场可用文件管理器打开 ISO 挂载目录确认 `airootfs.sfs` 的实际层级。修法：`unpackfs.conf` 改为 `/run/archiso/bootmnt/arch/x86_64/airootfs.sfs`，`install.sh` 按 `INSTALL_DIR`/`TARGET_ARCH` 自动重写该行，`calamares-before` 在解包前校验 source，并在 ISO 只被 udisks2 自动挂载到 `/run/media/liveuser/<LABEL>` 时补上 `/run/archiso/bootmnt` 链接。改完需重跑 `bash install.sh` 并 `make iso`，只改 Live 系统里的 `/etc/calamares` 重启即失效。
- **`calamares-final` 报 `failed to remove archiso hook from /etc/mkinitcpio.conf`（其实已删成功）**：`sed` 已把 `HOOKS=(... archiso)` 里的 `archiso` 删掉，但脚本随后用全文件 `grep -qE '(^|[[:space:]])archiso([[:space:]]|\))'` 复查，命中了 mkinitcpio.conf 头部注释 `# ... and the archiso hook`，于是误判失败并中断安装（目标盘其实已解包完成）。修法：只检查 `HOOKS=` 配置行（`grep -E '^[[:space:]]*HOOKS=' | tail -1`），不要对整份文件 grep；`sed` 也限定在 `HOOKS=` 行。现场判定：登录 Live 系统后看 `/run/archiso/airootfs/etc/mkinitcpio.conf` 第 3 行注释与第 8 行 `HOOKS=`，即可复现该假阳性。
- **`calamares-final` 报 `/boot/efi not mounted`：手动分区把 EFI 分区挂到了 `/boot`**：Calamares 按用户在分区器里选的挂载点挂载 FAT32 ESP（如 `/dev/sda1` vfat → `/tmp/calamares-root-*/boot`、`/dev/sda2` ext4 → `/`），而脚本写死检查 `/boot/efi` 并把它当 `--efi-directory`。现场判定：`lsblk -f` 看 FAT32 分区，再 grep `session.log` 中 `Running QList("mount", "-t", "vfat" ...)` 的目标路径。修法：用 `findmnt -n -o FSTYPE /boot/efi` / `/boot` 按文件系统类型（vfat/fat*/msdos）自动探测 ESP 目录，`--efi-directory` 与 `BOOTX64.EFI` 检查都使用该目录；`/boot/efi`（引导式擦盘方案）与 `/boot`（手动分区常见布局）都能装出可引导的 `--removable` GRUB。
- **安装后 GUI 用户 `sudo` 报"未出现在 sudoers 文件中"**：`users.conf` 的 `defaultGroups` 已把用户加进 `wheel`，但 `sudoersGroup0: wheel` 在 Calamares 3.4.2 上未生成任何 sudoers 文件。现场判定（装好的磁盘系统）：`id <用户名>` 显示已在 `wheel` 组，而 `/etc/sudoers.d/` 为空、`/etc/sudoers` 无 `%wheel` 规则。修法：`calamares-final` 显式写 `/etc/sudoers.d/10-wheel`（`%wheel ALL=(ALL:ALL) ALL`、`chmod 0440`、`visudo -cf` 校验），并对 `$TARGET_USER` 补 `usermod -aG wheel`；不依赖 Calamares 的 `sudoersGroup0` 生成 drop-in。已装好的旧系统若需补救，须从 Live ISO 挂载目标分区后 chroot 写入该 drop-in（用户自身无 sudo 无法自行提权）。
- **Ventoy 启动 Live ISO 时 Calamares 报 `unpackfs source not found: /run/archiso/bootmnt/arch/x86_64/airootfs.sfs`（安装中止在 job 9/24）**：现场判定看 `/home/liveuser/.cache/calamares/session.log`，`calamares-before` 退出码 1，且 `candidate mounts` 只有 `/run/media/liveuser/VTOYEFI`。根因：Ventoy 不建立 `/run/archiso/bootmnt`，而 `calamares-before` 执行那一刻 udisks2 尚未挂载 ISO 分区（`/run/media/liveuser/<LABEL>` 还不存在），所以旧脚本按 `/run/media/*` 找挂载点的兜底也失效；但内核参数 `copytoram` 已让 archiso hook 把 squashfs 复制到 `/run/archiso/copytoram/airootfs.sfs`。修法：`calamares-before` 按 `/run/archiso/copytoram/airootfs.sfs` → `/run/media/liveuser/*/<相对路径>` → `/run/media/*/*/<相对路径>` 等顺序查找真实 squashfs，再用**文件级软链**补到 `unpackfs.conf` 期望的 source 路径（同时兼容 copytoram 的扁平布局与 ISO 根目录布局，不干扰 ISO 挂载）。Live 系统里覆盖 `/usr/local/bin/calamares-before` 与 `/etc/calamares/` 后可立即重试，无需重打 ISO；正式打进 ISO 需重跑 `bash install.sh` 再 `make iso`。另注：在已启动的 Live 系统上跑 `install.sh --live` 若缺 pacman 同步库会卡在 `pacman -Sy`，可直接复制 bundle 到 `/etc/calamares` 并 `install -m 0755` 两个 helper 脚本覆盖。
- **BIOS/Legacy 启动报 `this GPT partition label contains no BIOS Boot Partition; embedding won't be possible` / `grub-install: error: will not proceed with blocklists`**：`grub-install --target=i386-pc` 在 GPT 盘上必须把 core.img 嵌入 1~2MiB 的 `bios_grub`（类型 `ef02`）分区，否则拒绝使用不可靠的 blocklists。现场判定：BIOS 测试机无 `/sys/firmware/efi`、`sfdisk -l /dev/sda` 显示 `Disklabel type: gpt` 且仅有 FAT32 + ext4 两个分区，`session.log` 中 `calamares-final` 在 `installing BIOS GRUB to /dev/sda` 处退出码 1。修法分两层：① `modules/partition.conf` 设 `defaultPartitionTableType: gpt` + `createHybridBootloaderLayout: true`，Calamares 引导式擦盘会同时预置 `bios_grub` 与 EFI 分区，同一方案兼容 UEFI 与 BIOS；② `calamares-final` 的 BIOS 分支用 `parted -m -s <disk> unit s print free` 找 GPT 头后首分区前的空闲区（标准 1MiB 对齐为 `34s..2047s`），调用 `parted -s -a none <disk> unit s mkpart primary <start>s <end>s` 与 `set <n> bios_grub on` 补建并 `partprobe`，`install.sh` 相应预装 `parted`；若空间不足则报可操作提示让用户回分区器建 `bios_grub`。手动分区也可直接选 MBR/msdos 分区表（GRUB 嵌入 MBR 后空隙，无需 `bios_grub`）。
- **安装后 UEFI 无法引导、目标根盘被补建 `bios_grub` 分区（LiveCD 以 BIOS 启动但目标机是 UEFI + 老 MBR 盘）**：旧 `calamares-final` 只用 `[[ -d /sys/firmware/efi ]]` 判定 UEFI。Ventoy 以 Legacy 模式启动 Live ISO 时 chroot 内没有 `/sys/firmware/efi`，于是脚本误走 BIOS 分支：把 `i386-pc` 模块与 BIOS 版 `grub.cfg` 写进 FAT32 ESP 根目录的 `/grub/`，还在目标盘（如 `/dev/sdb`）补建 1MB `bios_grub` 分区，完全没有装 UEFI GRUB；UEFI 固件找不到 Linux 启动项，只能进 BIOS 手选 `WindowsEFI`。现场判定：`lsblk` 看到目标盘多出 `bios_grub` 分区、`efibootmgr` 无 `arch-mini` 项、`ESP/EFI/` 下无 `arch-mini/` 目录，而 `ESP/grub/` 里是 `i386-pc` 模块。修法：改为**以实际挂载的 FAT32 ESP 为准**判定引导模式——先按 `findmnt` 的 FSTYPE 在 `/boot/efi`、`/boot` 找 ESP，找到就强制走 UEFI 分支（`grub-install --target=x86_64-efi` 不依赖根盘是 MBR 还是 GPT），并解析设备名取得 ESP 所在磁盘与分区号用于注册 NVRAM；只有确实没有 ESP 且非 UEFI 时才走 BIOS 分支。efivars 在 chroot 内不可写时先 `--no-nvram` + `efibootmgr -c`，再不行才退回 `--removable` 且备份原 `BOOTX64.EFI`。ESP 目录的探测与磁盘/分区号解析不要依赖 `lsblk -no PKNAME/PARTNUM`（部分精简 Live ISO 的 util-linux 不支持这两列）。
- **GRUB 菜单没有 Windows 项、开机只能进 BIOS 选 WindowsEFI**：两个叠加原因。① `--removable` 会覆盖固件通用回退引导 `EFI/BOOT/BOOTX64.EFI`（Windows/Ubuntu 的回退引导路径），且**不注册 NVRAM 启动项**，导致开机默认进 GRUB；② `os-prober` 在 Calamares 的 chroot 里无法运行（`ERROR: os-prober cannot start.` / `30_os-prober` 为空），脚本又没写 Windows chainload，于是 GRUB 菜单里选不到 Windows。注意 `EFI/Microsoft/Boot/bootmgfw.efi`、`BCD` 与 `Boot0001* Windows Boot Manager` 本身通常完好，Windows 并没有坏。修法：`calamares-final` 改为优先 `--bootloader-id=arch-mini` 注册独立 NVRAM 项，不动 `EFI/BOOT/BOOTX64.EFI`；仅当 NVRAM 不可写才用 `--removable` 并先备份原文件；若 ESP 上存在 `EFI/Microsoft/Boot/bootmgfw.efi`，自动在 `/etc/grub.d/40_custom` 追加 `search --fs-uuid <ESP_UUID>; chainloader /EFI/Microsoft/Boot/bootmgfw.efi` 并设 `GRUB_DISABLE_OS_PROBER=false`。已装好的系统可从 Live 挂载 ESP 与根分区后 chroot 补跑 `grub-install --target=x86_64-efi --efi-directory=/boot --bootloader-id=arch-mini --no-nvram`、写 `40_custom`、`grub-mkconfig -o /boot/grub/grub.cfg`，再在 Live 侧 `efibootmgr -c -d <ESP盘> -p <ESP分区号> -L arch-mini -l '\EFI\arch-mini\grubx64.efi'`。

## 交接检查清单

1. 先读本文、`README.md`、`args.sh`、`makefile`、`build.sh`、`mods/`，再动手。
2. 确认 `TARGET_DISTRO` 与 profile 目录一致；切换发行版后核对 `packages.<arch>` 与 `pacman.conf`。
3. 改动涉及 rootfs/CI 时，提交推送后重跑 workflow；本地验证启动新 ISO，不要复用旧产物。
4. 不要提交构建产物目录；修改引导配置时同时更新 grub 与 syslinux。
