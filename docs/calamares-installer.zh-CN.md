# 给 arch-mini ISO 打包 Calamares（GUI）安装器

> 目标：让 ISO 启动后，像其它发行版一样在 GUI 里**指定分区、格式化、指定挂载点、输入用户名/密码**，然后把 ISO 里的 squashfs 解压到目标硬盘，并应用这些设置。
> 本目录配套实现位于仓库根目录 [`calamares/`](../calamares/)，采用调研报告 [calamares-research.zh-CN.md](calamares-research.zh-CN.md) 的**路线甲**（解包 squashfs，完整保留定制）。

---

## 1. 这套实现包含什么

```
calamares/
├── settings.conf                       # Calamares 主配置：模块序列 + 两个脚本实例
├── modules/
│   ├── welcome.conf                    # 欢迎页分区提示（推荐擦盘、EFI 挂载点、BIOS/GPT 说明）
│   ├── unpackfs.conf                   # 解包 airootfs.sfs 到目标根分区
│   ├── shellprocess-before.conf        # Live 环境准备脚本（chroot 前）
│   ├── shellprocess-final.conf         # 目标系统收尾脚本（chroot 内）
│   ├── partition.conf                  # 手动分区 + 可选“擦盘”向导（GPT + hybrid BIOS/EFI 布局）
│   ├── users.conf                      # GUI 创建的用户进 wheel(sudo) 组
│   └── locale.conf                     # 保留中文字体/locale
├── branding/arch-mini/branding.desc    # 品牌文案（无需图片资源）
├── scripts/
│   ├── calamares-before                # 安装前：停 create-liveuser、校验 unpackfs 源与 ISO 挂载点（绝不停 lightdm）
│   └── calamares-final                 # 安装后：去 archiso hook、重建 initramfs、自动探测 ESP 装 GRUB、加固 root、关 liveuser、切回 NetworkManager
└── install.sh                          # 把上面这些装进 rootfs 的辅助脚本
```

**流程对应关系**（GUI 上看到的页面 → 背后动作）：

| GUI 页面 | 作用 |
| --- | --- |
| 欢迎 / 语言 / 键盘 | Calamares 内置模块，应用所选 locale |
| 分区 | 手动创建/格式化分区、指定挂载点（`/`、`/boot/efi`、`swap`）；也提供“擦盘”向导 |
| 用户 | 输入用户名 + 密码，加入 `wheel` 组获得 sudo |
| 安装（后台） | `unpackfs` 把 `/arch/x86_64/airootfs.sfs` 解到目标 → `calamares-final` 把 Live rootfs 改造成磁盘系统 |

`calamares-final` 做的收尾（与 `test/install-iso-to-disk.sh` 同源，详见其注释）：

1. 去掉 `/etc/mkinitcpio.conf` 里的 `archiso` hook（否则换 Root 失败，见 [PITFALLS](PITFALLS.zh-CN.md)）。
2. 删 `archiso.preset`、生成常规 `linux.preset`，按真实内核（`vmlinuz-linux` 或 manjaro 的 `vmlinuz-<kver>`）重建 initramfs。
3. 装引导器（以**实际挂载的 FAT32 ESP** 判定，不依赖 LiveCD 的启动模式或根盘 MBR/GPT 分区表）：有 ESP 就走 UEFI，优先 `--bootloader-id=arch-mini` 注册独立 NVRAM 启动项（不动 Windows/Ubuntu 的 `EFI/BOOT/BOOTX64.EFI`），efivars 不可写时才退回 `--removable` 并先备份原文件；检测到 ESP 上的 `EFI/Microsoft/Boot/bootmgfw.efi` 时自动在 `40_custom` 添加 Windows chainload 菜单项。无 ESP 且非 UEFI 时走 BIOS `i386-pc`，若 GPT 盘缺少 `bios_grub` 分区则用 `parted` 在首分区前的空闲区自动补建（1~2MiB，设 `bios_grub` 标志），避免 `will not proceed with blocklists`。清理 Live 内核参数。
4. 安全加固：`passwd -l root` 锁定 root，移除 PAM 的 `nullok`，`PermitRootLogin prohibit-password`（Live ISO 的默认 `root`/`root` 仅供调试，绝不能带进磁盘系统）。
5. 停并禁用 `create-liveuser.service`、删 liveuser 的 sudoers；显式写 `/etc/sudoers.d/10-wheel`（`%wheel ALL=(ALL:ALL) ALL`，`visudo -cf` 校验）并为 GUI 用户补 `usermod -aG wheel`，保证安装后可用 sudo；把 LightDM 自动登录用户改成 GUI 创建的用户。
6. 确保 `NetworkManager` enabled、`systemd-networkd` disabled，删 `20-wired.network`（与 Cinnamon 文档坑 7 一致）。
7. 校验 `/etc/fstab` 非空（由 Calamares fstab 模块按 UUID 生成）。
8. 卸载安装器本体：`pacman -R --noconfirm calamares kpmcore`（不带 `-s`，保留共享库与 `dosfstools` 等文件系统工具），删除 `/etc/calamares`、`/usr/local/bin/calamares-*` 与桌面启动器，让装好的系统干净。

---

## 2. 前置条件

1. 构建机是 Arch 系列宿主（首次 `make chroot` 需要 `pacstrap`）；已有一个可用的 rootfs（`new_building_os/`）。
2. rootfs 里 keyring 已初始化（本项目 `build.sh` 已对两个 profile 自动 `setup_keyring`）。
3. 包清单含 `grub` + `efibootmgr`（两个 profile 的 `packages.x86_64` 已预装，保证离线安装）。
4. 目标 ISO 有图形桌面（本方案在 Cinnamon 上验证思路；KDE/GNOME 同样适用，只需保证 `calamares` 能启动）。
5. 构建机可联网执行一次 `pacman -S calamares kpmcore dosfstools e2fsprogs xfsprogs btrfs-progs f2fs-tools parted efibootmgr`（由 `install.sh` 自动完成，只需一次，之后固化进 ISO）。`dosfstools` 等是 `kpmcore` 的可选依赖，不装的话 KPMCore 会在手动分区界面隐藏 FAT32，导致无法创建 EFI 分区；`parted` 供 BIOS+GPT 补建 `bios_grub` 使用；`efibootmgr` 供 UEFI 注册 NVRAM 启动项使用。

---

## 3. 打包步骤：把安装器装进 chroot 再打 ISO

> 关键顺序：**先 `make chroot` 进入 rootfs → 在 chroot 内安装 Calamares → 退出 chroot → `make iso`**。
> ISO 是 rootfs 的快照，不能在 `make iso` 之后才装。

以下假设你已在 Arch 构建机上，且**假设你的路径为 `/mnt/D/arch-mini`** 作为项目目录；请按自己的实际路径替换下面命令中的目录。

### 3.1 先把 bundle 放进 rootfs（进入 chroot 之前，宿主机侧）

```bash
cd <你的工程目录>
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

# 确认安装成功（含 FAT32/EFI 所需的 dosfstools 与 BIOS+GPT 所需的 parted）
pacman -Q calamares kpmcore dosfstools e2fsprogs xfsprogs btrfs-progs f2fs-tools parted
command -v mkfs.fat parted
ls /etc/calamares/settings.conf /usr/local/bin/calamares-final

exit    # 退出 chroot
```

`install.sh` 无参数时通过 `/proc/1/root` 与 `/` 的 inode 差异自动判定处于 chroot，做四件事：

- `pacman -S --noconfirm --needed calamares kpmcore dosfstools e2fsprogs xfsprogs btrfs-progs f2fs-tools`（若 `sync/*.db` 被清理过会先自动 `pacman -Sy`；要求 keyring 正常；安装后校验 `mkfs.fat` 存在）。`kpmcore` 只列出本机有对应 `mkfs.*` 工具的文件系统，缺 `dosfstools` 就没有 `fat32` 选项。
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
cd <你的工程目录>
printf '<密码>\n' | sudo -S -p "" bash calamares/install.sh new_building_os
printf '<密码>\n' | sudo -S -p "" ls new_building_os/etc/calamares/settings.conf \
    new_building_os/usr/local/bin/calamares-final \
    new_building_os/usr/share/applications/arch-mini-install.desktop
TARGET_DISTRO=manjaro TARGET_NAME=manjaro-cinnamon TARGET_BUSINESS_NAME="Manjaro Cinnamon" \
  bash ./build.sh --iso
```

> 宿主机模式用 `chroot ... pacman -S`，需 rootfs 的 `/dev`、`/proc`、`/sys` 已挂载且 keyring 可用；若报挂载点缺失，先按 `build.sh --chroot` 的挂载逻辑 bind mount 后再调用。
> 非交互喂命令时若 sudo 凭证已缓存，多喂的密码行会被当成命令执行（曾出现 `<密码>: command not found`）；更稳的是先 `sudo -v`，再用命令作参数。

---

## 4. 使用 ISO 安装到磁盘（用户视角）

1. 用 ISO 启动，进入桌面（liveuser 自动登录）。
2. 打开桌面的 **“Install Linux”** 启动器（或终端 `calamares`）。
3. 依次填写：语言 → 键盘 → 分区 → 用户（用户名/密码）→ 摘要。
   - **分区**：至少给 `/`；UEFI 还需一个 FAT32 分区挂载 `/boot/efi`（512M 足够）。可用“擦盘”向导（GPT + hybrid BIOS/EFI 布局，自动含 `bios_grub` 与 EFI）+root。BIOS/Legacy 手动分区若用 GPT，需另建 1~2MiB 无文件系统分区并设 `bios_grub` 标志（或选 MBR/msdos 分区表）。
   - 选“手动分区”时可自定义大小、文件系统与挂载点，正是这套方案的卖点。
   - 若“文件系统”下拉里看不到 `fat32`（只显示 ext2/ext3/ext4/swap/LUKS/MINIX），是 rootfs 缺 `dosfstools`：KPMCore 按 `mkfs.*` 工具是否存在过滤列表，重跑 `install.sh` 或 `pacman -S dosfstools` 后重启 Calamares 即可。
4. 点“安装”，Calamares 会解包 squashfs 并在目标系统内执行收尾脚本。
5. 完成后重启、拔掉 ISO，应从磁盘进入图形登录界面，用第 3 步创建的用户登录。

---

## 5. 验证清单（打包后 / 安装后）

打包后在 rootfs 内检查：

```bash
pacman -Q calamares kpmcore dosfstools
command -v mkfs.fat
ls -l /etc/calamares/settings.conf /etc/calamares/modules/unpackfs.conf \
      /etc/calamares/branding/*/branding.desc
ls -l /usr/local/bin/calamares-before /usr/local/bin/calamares-final
grep -c 'shellprocess@final' /etc/calamares/settings.conf   # 应为 2：instances + exec
```

安装到磁盘后在目标系统内检查：

```bash
grep HOOKS /etc/mkinitcpio.conf              # 不应含 archiso
ls /etc/mkinitcpio.d/linux.preset            # 存在，archiso.preset 已删
ls /boot/efi/EFI/arch-mini/grubx64.efi        # UEFI GRUB 存在（/boot 为 ESP 时路径为 /boot/EFI/arch-mini/）
efibootmgr | grep -i arch-mini                # 已注册独立 NVRAM 启动项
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
- **已实测真实装盘全流程**：GUI 分区 → 解包 squashfs → `calamares-final` 收尾 → 重启进磁盘；实测中发现 Ventoy+`copytoram` 找不到 squashfs、以及 UEFI/BIOS 引导模式误判与 Windows 双启动缺失问题，均已修复（详见 `PITFALLS.zh-CN.md` G 节）。新版引导逻辑需在下一轮 ISO 上回归验证。
- **`calamares-before` 不要停 lightdm**：它运行在 lightdm 的 liveuser 会话内，停掉 lightdm 会让 systemd 连 Calamares 一起 SIGKILL，表现为点安装后黑屏、目标盘为空（详见 `PITFALLS.zh-CN.md` G 节）。
- **在 Live 系统里预览 GUI**：把 `calamares/` 放进系统后执行 `bash install.sh --live`（跳过 chroot 守卫，直接装进当前 Live 系统，重启即失效）；正式打 ISO 仍按第 3 节装进 rootfs。
- **模块名随版本增删**：`settings.conf` 里的 `networkcfg` / `services-systemd` / `hwclock` 等在不同 Calamares 版本可能改名。若启动报“module not found”，用 `calamares -d` 看 Modules 页，删掉缺失模块即可（不影响核心流程）。
- **`unpackfs` 路径与 Ventoy / `copytoram`**：`build.sh` 把 squashfs 放在 `<ISO>/arch/x86_64/airootfs.sfs`（内核/initramfs 才在 `arch/boot/x86_64/`），原生 archiso 启动时 ISO 挂载于 `/run/archiso/bootmnt`，故正确 source 为 `/run/archiso/bootmnt/arch/x86_64/airootfs.sfs`。`install.sh` 会按 `INSTALL_DIR` 与 `TARGET_ARCH` 自动重写该路径。实测 **Ventoy 启动**时 `/run/archiso/bootmnt` 根本不存在，且 `calamares-before` 执行时 udisks2 尚未自动挂载 ISO（只看到 `/run/media/liveuser/VTOYEFI`），导致 `ERROR: unpackfs source not found` 安装中止；但内核参数 `copytoram` 已让 archiso hook 把 squashfs 复制到 `/run/archiso/copytoram/airootfs.sfs`。现 `calamares-before` 按 `/run/archiso/copytoram/airootfs.sfs` → `/run/media/*/*/<相对路径>` 等顺序查找，并用文件级软链补到 `unpackfs.conf` 期望的路径，原生启动与 Ventoy 启动均可用。
- **`calamares-final` 去 archiso hook 的校验范围**：mkinitcpio.conf 的头部注释含 `the archiso hook`，全文件 grep 会假阳性报 `failed to remove archiso hook`；脚本现只检查 `HOOKS=` 行（详见 `PITFALLS.zh-CN.md`）。
- **EFI 分区挂载点与 MBR + UEFI 兜底**：手动分区既可以把 FAT32 ESP 挂到 `/boot/efi`（引导式擦盘方案默认），也可以直接挂到 `/boot`；`calamares-final` 用 `findmnt` 按 filesystem type 自动探测 ESP 目录，并从设备名解析 ESP 所在磁盘与分区号（不依赖 `lsblk` 的 `PKNAME`/`PARTNUM` 列）。**只要存在 ESP 就走 UEFI 分支**，即便根盘是老式 MBR 分区表、或 LiveCD 以 BIOS/Legacy 模式（如 Ventoy）启动；只有确实没有 ESP 且非 UEFI 时才走 BIOS 分支。`EFI/arch-mini/grub.cfg` stub 缺失时会按 `/boot`（ESP 作 `/boot`）或 `/boot/efi`（标准布局）分别重建。UEFI 优先注册独立 NVRAM 项 `--bootloader-id=arch-mini`，NVRAM 不可写才退回 `--removable` 并备份原 `BOOTX64.EFI`；若 ESP 有 Windows EFI 文件，会自动加入 Windows Boot Manager 菜单项。详见 `PITFALLS.zh-CN.md` G 节。
- **BIOS + GPT 的 `bios_grub` 要求**：`partition.conf` 设 `defaultPartitionTableType: gpt` 与 `createHybridBootloaderLayout: true`，引导式擦盘同时生成 `bios_grub` 与 EFI 分区，同一方案在 UEFI 与 Legacy/BIOS 下都能装；手动分区漏建时 `calamares-final` 用 `parted` 在首分区前的空闲区建分区并设 `bios_grub` 标志兜底（详见 `PITFALLS.zh-CN.md`）。
- **路线甲的固有限制**：解包 squashfs 装出的系统不受 ArchWiki “受支持安装方法” 背书；内核无包管理记录，`pacman -Syu` 升内核时需留意（见调研报告路线甲缺点）。若要长期交付，按调研报告路线乙改为 pacstrap 全新安装。
- **root 默认密码**：Live ISO 的 root 密码默认 `root`、仅供 SSH 调试；`calamares-final` 已锁定 root 并移除 `nullok`，安装后的磁盘系统不能用默认密码的 root 登录，请用 GUI 用户的 sudo。

---

## 7. 相关文档

- [Calamares 方案调研（可行性、现成方案、路线对比）](calamares-research.zh-CN.md)
- [把生成的 ISO 装到磁盘（解包 vs 安装器）](install-your-iso.zh-CN.md)
- [Cinnamon 安装与自动登录](cinnamon-installation.zh-CN.md)
- [踩坑记录（Switch Root / initramfs）](PITFALLS.zh-CN.md)
- [VBox SSH 调试与 Windows 同步工作流](vbox-ssh-workflow.zh-CN.md)
