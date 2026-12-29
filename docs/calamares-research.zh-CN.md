# Calamares（GUI 安装）方案调研：可行性、现成脚本与 arch-mini 适配

> 本文只做调研与方案对比，**不含实施改动**。目标是为 arch-mini 补充 GUI 安装方式，覆盖 `archlinux` 与 `manjaro` 两个 profile。
> 结论先行：**Calamares 包本身可以直接装，但"装包 ≠ 能用"——必须配一套发行版专属的配置文件，Live ISO 里还要辅助脚本；网上有现成方案，但没有一套能直接套用到 arch-mini，需要在现成模块配置基础上定制收尾脚本。**

## 1. 先回答两个核心问题

### 1.1 Calamares 需要脚本才能安装吗？

要区分三层，"需不需要脚本"的答案不同：

| 层次 | 是否要脚本/配置 | 说明 |
| --- | --- | --- |
| **安装 Calamares 程序** | 不需要 | 官方仓库有 `calamares` 包，`pacman -S calamares` 即可（Arch 在 `extra`，Manjaro 仓库同样提供）。本机测试机当前 SSH 未开放，未实时核对版本，实施前用 `pacman -Ss calamares` 确认。 |
| **让 Calamares 能跑起来** | **必须配置** | Calamares 官方 README 原话："not a ready to use application"，发行版必须提供 `/etc/calamares/settings.conf`、各 `modules/*.conf`、`branding/`。没有这套配置，启动即报缺配置。 |
| **让它在 arch-mini 的 Live ISO 里正确装盘** | **必须写辅助脚本** | 至少两个：启动前的 `calamares-before`（卸载 overlay、停 Live 服务）、安装后的 `calamares-final`（去 archiso hook、重建 initramfs、设 root 密码、关 liveuser、写 fstab/grub）。arch-mini 的定制点比标准 archiso 多，这层脚本是工作量主体。 |

所以准确说法是：**装 Calamares 不需要脚本；让它把你定制的 ISO 装成可用系统，绕不开配置和脚本。**

### 1.2 网上有现成脚本吗？

有，四套可参考，但都能不能直接用于 arch-mini：

| 方案 | 提供什么 | 获取 | 对 arch-mini 的可用性 |
| --- | --- | --- | --- |
| **ALCI**（Arch Linux Calamares Installer，`alci-iso-pure` / `-zen`） | 完整 archiso profile + Calamares 配置 + `installation-scripts/`（脚本 30 清缓存重下、脚本 40 复用缓存）；`airootfs/usr/local/bin` 下有 `Installation_guide`、`choose-mirror`、`alci-displaymanager-check` 等启动/检查脚本 | `github.com/arch-linux-calamares-installer/alci-iso-pure` | **配置模板价值高，整体不可直接用**：它基于标准 archiso 的 `mkarchiso` 一次性构建，和 arch-mini 的两阶段 `make chroot → make iso` 流程不同；且项目已随 ArcoLinux 于 2025 年停维护（仓库可读不再更新） |
| **`archiso-calamares-config`**（AUR） | 名为 "Calamares for Archiso" 的配置包，上游 `gitlab.com/uaiso/labs/uarchiso` | `aur.archlinux.org/packages/archiso-calamares-config`（版本 73-1，2023 年） | 方向对口（archiso 专用），但较旧；**其 PKGBUILD 页面在本环境被 Bot 验证拦截，未读到实际安装文件清单，需人工核对后再决定** |
| **vidalinux/archiso** | 明确提供 `calamares`、`calamares-before`、`calamares-final` 三个脚本，用 `wget` 放进 `airootfs/usr/local/bin/` 并在 `profiledef.sh` 配权限 | 教程 `wiki.vidalinux.org/index.php?title=Howto_create_own_archlinux_distro` | **三脚本命名和结构最值得参考**；属于个人发行版方案，需按 arch-mini 现状重写内部逻辑 |
| **Manjaro 官方**（`gitlab.manjaro.org/applications/calamares`） | 成熟 `settings.conf`（模块序列：`welcome → locale → keyboard → partition → users → summary`，exec 阶段 `mount → unpackfs → machineid → fstab → locale → ... → bootloader → umount`）、`branding: manjaro` | GitLab 仓库，多版本分支（3.2.x-stable 等） | **只适合 manjaro profile 当参考**，不能整包搬到 Arch（原因见现有 `install-your-iso.zh-CN.md` 第 4 节）；对 archlinux profile 只能借模块组织方式 |

> 现有 `install-your-iso.zh-CN.md` 3.2 节提到的 `archlinux-calamares`（GitHub）方案，本次未重新核实其现状，仍按原文"问题较多、勿用于生产"看待。

## 2. 为什么现成方案不能整包搬：arch-mini 的差异清单

这些差异决定了"抄配置可以、抄脚本不行"：

| 差异点 | arch-mini 现状 | 标准 archiso / 现成方案的假设 |
| --- | --- | --- |
| 构建流程 | 两阶段：`build.sh --chroot` 产出可复用 rootfs，`--iso` 再打包 | `mkarchiso` 一次性从 profile 构建 |
| squashfs 路径 | `/arch/x86_64/airootfs.sfs`（见 `build.sh` / `install-iso-to-disk.sh`） | 与标准 archiso 一致；内核/initramfs 才在 `arch/boot/x86_64/` |
| initramfs | 强制 `udev + archiso` hook（否则 Switch Root 失败，见 `PITFALLS.zh-CN.md`） | 装到磁盘后必须是**不含** archiso hook 的常规 initramfs |
| liveuser | 开机由 `create-liveuser.service` 创建，ISO 不固化用户 | 现成脚本通常假设用户已在 ISO 里 |
| root/SSH | root 密码默认 `root` + PAM `nullok`（为 liveuser）+ `PermitRootLogin yes`（`02-ssh-mod`） | 装盘后必须改掉默认密码，否则等于裸奔 |
| 网络 | 手动切到 NetworkManager（删 `20-wired.network`） | 发行版各自的 netinstall 配置 |
| 语言 | 中文 `zh_CN.UTF-8`（`--zh-CN`） | 多为英文默认 |
| keyring | 本次刚修：两个 profile 都在新 rootfs 内重建 trustdb | 现成方案未必处理新 rootfs 验签问题 |
| 内核命名 | archlinux=`vmlinuz-linux`；manjaro=`vmlinuz-<kver>`（preset 按实际内核生成） | 各方案按自己约定写死路径 |

## 3. 两条可行路线（实施前的决策点）

### 路线甲：Calamares 解包 arch-mini 的 squashfs（GUI 版 `install-iso-to-disk.sh`）

- **做什么**：`unpackfs` 模块指向 arch-mini 自己的 `/arch/x86_64/airootfs.sfs`，把定制好的 rootfs 解到目标分区，`calamares-final` 复用 `install-iso-to-disk.sh` 已验证的收尾逻辑（去 archiso hook、重建 initramfs、装 GRUB、写 fstab、设 root 密码、关 liveuser 服务）。
- **优点**：完整保留桌面/主题/中文/liveuser 等定制；可离线；与现有路线 A 同源，风险可控。
- **缺点**：ArchWiki 明确把"解包 squashfs"列为**非受支持**安装方法；内核无正常包管理记录，`pacman -Syu` 升内核时需留意；交付给他人长期使用时规范性问题。
- **适配两个 profile**：配置骨架共用，仅内核路径、keyring 名、mirror 工具（reflector vs pacman-mirrors）分支处理。

### 路线乙：Calamares 走标准 pacstrap 全新安装（发行版正式路线）

- **做什么**：用 Calamares 的 `netinstall` / 包清单模块从软件源装干净系统，定制内容靠包清单 + 安装后脚本复现（就是 `install-your-iso.zh-CN.md` 3.3 节的三招）。
- **优点**：ArchWiki 支持的安装方式，系统干净可升级。
- **缺点**：不自动保留定制；需要在线源或自建 `file://` 本地仓库；arch-mini 的"原样复刻"卖点丢失。
- **适配两个 profile**：manjaro 必须用自己的仓库/内核/`mhwd`/双 keyring，archlinux 用官方源；两套模块配置差异大，基本要做两份。

**建议**：先做路线甲验证 GUI 流程跑通（复用已验证的收尾逻辑，工作量小、风险低），同时把定制内容整理成包清单+安装后脚本；若日后要交付正式系统，再切换到路线乙。这与现有文档"路线 A 保留定制 / 路线 B 干净可升级"的取舍一致。

## 4. 实施时必须处理的 arch-mini 特有差异（两个 profile 通用清单）

无论选哪条路线，以下差异都必须在 Calamares 配置/脚本里体现，否则装出的系统不可用：

1. **squashfs 路径**：arch-mini 与标准 archiso 一致，都是 `/arch/x86_64/airootfs.sfs`（`arch/boot/x86_64/` 下只有 vmlinuz 与 initramfs.img）；Live 下 `unpackfs.conf` 的 `source` 为 `/run/archiso/bootmnt/arch/x86_64/airootfs.sfs`，多写一层 `boot` 会报"源文件系统不存在"。
2. **去 Live initramfs**：当前 initramfs 含 `archiso` hook（用于 Live 挂载 squashfs）；装到磁盘后必须改为不含 archiso 的普通 initramfs 并重建，否则开机必现 Switch Root 失败。
3. **root 密码与 PAM**：`passwd root` 改掉默认的 `root` 密码，并移除 `pam_unix.so` 的 `nullok`（`01-base-mod` 为 liveuser 加的），否则公开的默认密码 + SSH 对外 = 裸奔。
4. **liveuser 服务**：`systemctl disable --now create-liveuser.service`，删除 `/etc/sudoers.d/liveuser`；是否保留按交付场景决定。
5. **网络配置**：确认 `NetworkManager.service` enabled、`systemd-networkd` disabled、无 `20-wired.network`。
6. **本地化**：保留 `zh_CN.UTF-8` 的 `/etc/locale.conf` 与已生成的 locale。
7. **keyring**：新 rootfs 需 `pacman-key --init` + `--populate`；manjaro 需 `archlinux manjaro` 两个，archlinux 只需 `archlinux`（见 build.sh 的 `setup_keyring`）。
8. **引导与 fstab**：按 UUID 写 fstab；EFI 分区挂载 `/boot/efi`；GRUB 内核参数去掉 `copytoram`/`archisobasedir`/`cow_spacesize` 等 Live 专用项。
9. **profile 差异**：archlinux 内核 `/boot/vmlinuz-linux`；manjaro 按 `vmlinuz-<kver>` 精确定位，镜像用 `pacman-mirrors` 不用 `reflector`，双 keyring。

## 5. 待人工核对/验证的事项

- [ ] 在构建机执行 `pacman -Ss calamares` 确认两个 profile 仓库中的包名与版本（本次测试机 SSH 未开放，未能实时核对）。
- [ ] 人工打开 `aur.archlinux.org/packages/archiso-calamares-config` 的 PKGBUILD（本环境被 Bot 验证拦截），确认它到底安装哪些文件到 `/etc/calamares/`。
- [ ] 若采用 Manjaro 配置，核对当前 `calamares` 版本与 `settings.conf` 模块名是否匹配（模块随版本增删）。
- [ ] 决定路线甲/乙后再评估：是否需要把 `install-iso-to-disk.sh` 的收尾逻辑抽成可被 Calamares 调用的独立脚本。

## 6. 相关文档

- [安装你生成的 ISO（两条路线）](install-your-iso.zh-CN.md)
- [Cinnamon 安装与自动登录](cinnamon-installation.zh-CN.md)
- [踩坑记录（Switch Root / initramfs）](PITFALLS.zh-CN.md)
