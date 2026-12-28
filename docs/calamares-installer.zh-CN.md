# 给 arch-mini ISO 打包 Calamares（GUI）安装器

> 目标：让 ISO 启动后，像其它发行版一样在 GUI 里**指定分区、格式化、指定挂载点、输入用户名/密码**，然后把 ISO 里的 squashfs 解压到目标硬盘，并应用这些设置。
> 本目录配套实现位于仓库根目录 [`calamares/`](../calamares/)，采用调研报告 [calamares-research.zh-CN.md](calamares-research.zh-CN.md) 的**路线甲**（解包 squashfs，完整保留定制）。

---

## 1. 这套实现包含什么

```
calamares/
├── settings.conf                       # Calamares 主配置：模块序列 + 两个脚本实例
├── modules/
│   ├── unpackfs.conf                   # 解包 airootfs.sfs 到目标根分区
│   ├── shellprocess-before.conf        # Live 环境准备脚本（chroot 前）
│   ├── shellprocess-final.conf         # 目标系统收尾脚本（chroot 内）
│   ├── partition.conf                  # 手动分区 + 可选“擦盘”向导
│   ├── users.conf                      # GUI 创建的用户进 wheel(sudo) 组
│   └── locale.conf                     # 保留中文字体/locale
├── branding/arch-mini/branding.desc    # 品牌文案（无需图片资源）
├── scripts/
│   ├── calamares-before                # 安装前：停 liveuser/lightdm 服务
│   └── calamares-final                 # 安装后：去 archiso hook、重建 initramfs、装 GRUB、加固 root、关 liveuser、切回 NetworkManager
└── install.sh                          # 把上面这些装进 rootfs 的辅助脚本
```

**流程对应关系**（GUI 上看到的页面 → 背后动作）：

| GUI 页面 | 作用 |
| --- | --- |
| 欢迎 / 语言 / 键盘 | Calamares 内置模块，应用所选 locale |
| 分区 | 手动创建/格式化分区、指定挂载点（`/`、`/boot/efi`、`swap`）；也提供“擦盘”向导 |
| 用户 | 输入用户名 + 密码，加入 `wheel` 组获得 sudo |
| 安装（后台） | `unpackfs` 把 `/arch/boot/x86_64/airootfs.sfs` 解到目标 → `calamares-final` 把 Live rootfs 改造成磁盘系统 |

`calamares-final` 做的收尾（与 `test/install-iso-to-disk.sh` 同源，详见其注释）：

1. 去掉 `/etc/mkinitcpio.conf` 里的 `archiso` hook（否则换 Root 失败，见 [PITFALLS](PITFALLS.zh-CN.md)）。
2. 删 `archiso.preset`、生成常规 `linux.preset`，按真实内核（`vmlinuz-linux` 或 manjaro 的 `vmlinuz-<kver>`）重建 initramfs。
3. 装 UEFI GRUB（用 `--removable` 生成固件通用 fallback `EFI/BOOT/BOOTX64.EFI`，兼容 VBox）；BIOS 下走 `i386-pc`。清理 Live 内核参数。
4. 安全加固：`passwd -l root` 锁定 root，移除 PAM 的 `nullok`，`PermitRootLogin prohibit-password`（Live ISO 的默认 `root`/`root` 仅供调试，绝不能带进磁盘系统）。
5. 停并禁用 `create-liveuser.service`、删 liveuser 的 sudoers；把 LightDM 自动登录用户改成 GUI 创建的用户。
6. 确保 `NetworkManager` enabled、`systemd-networkd` disabled，删 `20-wired.network`（与 Cinnamon 文档坑 7 一致）。
7. 校验 `/etc/fstab` 非空（由 Calamares fstab 模块按 UUID 生成）。

---

## 2. 前置条件

1. 构建机是 Arch 系列宿主（首次 `make chroot` 需要 `pacstrap`）；已有一个可用的 rootfs（`new_building_os/`）。
2. rootfs 里 keyring 已初始化（本项目 `build.sh` 已对两个 profile 自动 `setup_keyring`）。
3. 包清单含 `grub` + `efibootmgr`（两个 profile 的 `packages.x86_64` 已预装，保证离线安装）。
4. 目标 ISO 有图形桌面（本方案在 Cinnamon 上验证思路；KDE/GNOME 同样适用，只需保证 `calamares` 能启动）。
5. 构建机可联网执行一次 `pacman -S calamares kpmcore`（只需一次，之后固化进 ISO）。

---

## 3. 打包步骤：把安装器装进 chroot 再打 ISO

> 关键顺序：**先 `make chroot` 进入 rootfs → 在 chroot 内安装 Calamares → 退出 chroot → `make iso`**。
> ISO 是 rootfs 的快照，不能在 `make iso` 之后才装。

以下假设你已在 Arch 构建机上，`/mnt/D/arch-mini` 为项目目录。

### 3.1 先把 bundle 放进 rootfs（进入 chroot 之前，宿主机侧）

```bash
cd /mnt/D/arch-mini
ls calamares/settings.conf calamares/scripts/      # 确认已从开发机同步过来
sudo mkdir -p new_building_os/root/calamares-bundle
sudo cp -a calamares/. new_building_os/root/calamares-bundle/
```

> `build.sh --chroot` 只把 `mods/` 复制到 `/root/mods` 并在结束时删除，不会自动带 `calamares/`，所以要手动拷进 `new_building_os/root/`。

### 3.2 进入 chroot 安装

```bash
TARGET_DISTRO=manjaro TARGET_NAME=manjaro-cinnamon TARGET_BUSINESS_NAME="Manjaro Cinnamon" make chroot
#   archlinux profile 把三个变量换成 archlinux / arch-base / "Arch Linux Base"
```

`make chroot` 挂好 rootfs、应用 mods 后给你一个交互 shell。在 **chroot 内**执行：

```bash
bash /root/calamares-bundle/install.sh      # 无参数即自动识别 chroot；--in-chroot 仍兼容

# 确认安装成功
pacman -Q calamares kpmcore
ls /etc/calamares/settings.conf /usr/local/bin/calamares-final

exit    # 退出 chroot
```

`install.sh` 无参数时通过 `/proc/1/root` 与 `/` 的 inode 差异自动判定处于 chroot，做四件事：

- `pacman -S --noconfirm --needed calamares kpmcore`（要求 keyring 正常）。
- 复制 `settings.conf`、`modules/`、`branding/` 到 `/etc/calamares/`。
- 复制 `calamares-before`、`calamares-final` 到 `/usr/local/bin/` 并设 0755。
- 覆写 `/usr/share/applications/calamares.desktop`（Manjaro 的 `calamares` 包自带，原名“Install Manjaro Linux”），改为中性的“Install Linux”，并删除旧的 `arch-mini-install.desktop`；桌面菜单里只保留**一个**安装器入口，且保留包自带的 `calamares_polkit` 提权包装。

> 若 rootfs 已在 chroot 里装好桌面/中文（`test/install-cinnamon.sh`），顺序无所谓：安装器与桌面互不影响，最后一起打进 ISO。
> 若 `pacman -S calamares` 报签名错误，先在 chroot 内 `pacman-key --init && pacman-key --populate`（manjaro 加 `manjaro`）；本项目 `build.sh` 已在新 rootfs 做过，通常不会再遇到。

### 3.3 打 ISO

```bash
TARGET_DISTRO=manjaro TARGET_NAME=manjaro-cinnamon TARGET_BUSINESS_NAME="Manjaro Cinnamon" make iso
```

产物在 `dist/manjaro-cinnamon-1.0.0-*.iso`。

### 3.4 非交互 one-shot（CI / 脚本化，跳过交互 chroot）

直接挂载 rootfs 后调用 `install.sh` 的宿主机模式：

```bash
cd /mnt/D/arch-mini
printf '1\n' | sudo -S -p "" bash calamares/install.sh new_building_os
printf '1\n' | sudo -S -p "" ls new_building_os/etc/calamares/settings.conf \
    new_building_os/usr/local/bin/calamares-final \
    new_building_os/usr/share/applications/arch-mini-install.desktop
TARGET_DISTRO=manjaro TARGET_NAME=manjaro-cinnamon TARGET_BUSINESS_NAME="Manjaro Cinnamon" \
  bash ./build.sh --iso
```

> 宿主机模式用 `chroot ... pacman -S`，需 rootfs 的 `/dev`、`/proc`、`/sys` 已挂载且 keyring 可用；若报挂载点缺失，先按 `build.sh --chroot` 的挂载逻辑 bind mount 后再调用。
> 非交互喂命令时若 sudo 凭证已缓存，多喂的密码行会被当成命令执行（曾踩过 `1: command not found`）；更稳的是先 `sudo -v`，再用命令作参数。

---

## 4. 使用 ISO 安装到磁盘（用户视角）

1. 用 ISO 启动，进入桌面（liveuser 自动登录）。
2. 打开桌面的 **“Install Linux”** 启动器（或终端 `calamares`）。
3. 依次填写：语言 → 键盘 → 分区 → 用户（用户名/密码）→ 摘要。
   - **分区**：至少给 `/`；UEFI 还需一个 FAT32 分区挂载 `/boot/efi`。可用“擦盘”向导自动建 EFI(512M)+root。
   - 选“手动分区”时可自定义大小、文件系统与挂载点，正是这套方案的卖点。
4. 点“安装”，Calamares 会解包 squashfs 并在目标系统内执行收尾脚本。
5. 完成后重启、拔掉 ISO，应从磁盘进入图形登录界面，用第 3 步创建的用户登录。

---

## 5. 验证清单（打包后 / 安装后）

打包后在 rootfs 内检查：

```bash
pacman -Q calamares kpmcore
ls -l /etc/calamares/settings.conf /etc/calamares/modules/unpackfs.conf \
      /etc/calamares/branding/arch-mini/branding.desc
ls -l /usr/local/bin/calamares-before /usr/local/bin/calamares-final
grep -c 'shellprocess@final' /etc/calamares/settings.conf   # 应为 2：instances + exec
```

安装到磁盘后在目标系统内检查：

```bash
grep HOOKS /etc/mkinitcpio.conf              # 不应含 archiso
ls /etc/mkinitcpio.d/linux.preset            # 存在，archiso.preset 已删
ls /boot/efi/EFI/BOOT/BOOTX64.EFI            # UEFI fallback 引导器存在
passwd -S root | awk '{print $2}'            # 应为 L（锁定）
systemctl is-enabled NetworkManager.service  # enabled
systemctl is-enabled systemd-networkd.service # disabled
systemctl is-enabled create-liveuser.service # disabled
cat /etc/fstab                               # 非空，按 UUID
whoami                                       # GUI 创建的用户
```

---

## 6. 已知边界与待验证

- **已在 Live CD 上实测 GUI 启动与模块加载**（Calamares 3.4.2）：`settings.conf` 补齐必需键 `hide-back-and-next-during-exec`、`quit-at-end`；`branding.desc` 补齐 `slideshow`、`images`、`productIcon`/`productLogo`（配套 `icon.svg`，缺失会在 `Branding.cpp` 触发 Qt 断言崩溃）；`partition.conf` 使用 `defaultFileSystemType`；exec 序列删除不存在的 `services-systemd` 模块。启动后 56 个模块加载正常、可见欢迎页与分区页，仅剩 `os-prober` 与"尚未选择分区方案"等 Live 环境预期提示。
- **尚未完成真实装盘全流程**：用 GUI 分区 → 解包 squashfs → `calamares-final` 收尾 → 重启进磁盘，仍需你在测试机上实测一次。
- **在 Live 系统里预览 GUI**：把 `calamares/` 放进系统后执行 `bash install.sh --live`（跳过 chroot 守卫，直接装进当前 Live 系统，重启即失效）；正式打 ISO 仍按第 3 节装进 rootfs。
- **模块名随版本增删**：`settings.conf` 里的 `networkcfg` / `services-systemd` / `hwclock` 等在不同 Calamares 版本可能改名。若启动报“module not found”，用 `calamares -d` 看 Modules 页，删掉缺失模块即可（不影响核心流程）。
- **`unpackfs` 路径**：写死为 `/run/archiso/bootmnt/arch/boot/x86_64/airootfs.sfs`（arch-mini 实际布局）。若构建流程改了 `archisobasedir` 或安装目录，需同步改 `modules/unpackfs.conf`。
- **路线甲的固有限制**：解包 squashfs 装出的系统不受 ArchWiki “受支持安装方法” 背书；内核无包管理记录，`pacman -Syu` 升内核时需留意（见调研报告路线甲缺点）。若要长期交付，按调研报告路线乙改为 pacstrap 全新安装。
- **root 默认密码**：Live ISO 的 root 密码默认 `root`、仅供 SSH 调试；`calamares-final` 已锁定 root 并移除 `nullok`，安装后的磁盘系统不能用默认密码的 root 登录，请用 GUI 用户的 sudo。

---

## 7. 相关文档

- [Calamares 方案调研（可行性、现成方案、路线对比）](calamares-research.zh-CN.md)
- [把生成的 ISO 装到磁盘（解包 vs 安装器）](install-your-iso.zh-CN.md)
- [Cinnamon 安装与自动登录](cinnamon-installation.zh-CN.md)
- [踩坑记录（Switch Root / initramfs）](PITFALLS.zh-CN.md)
- [VBox SSH 调试与 Windows 同步工作流](vbox-ssh-workflow.zh-CN.md)
