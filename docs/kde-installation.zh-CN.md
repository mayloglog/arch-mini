# 在 arch-mini 中安装 KDE Plasma 桌面并以 liveuser 自动登录

> 目标效果：开机 → SDDM 自动以 `liveuser` 登录 → 直接进入 Plasma 桌面，无需输入密码。
> 命令按 Arch 官方仓库现状核对过（Plasma 元包 `plasma-meta`、显示管理器 SDDM）；从 SSH 连接时可整段粘贴，在 VBox 控制台逐字输入时优先用文中的短命令。

## 1. 先选目标

| 目标 | 做法 | 重启后 |
| --- | --- | --- |
| 临时在 Live ISO 里看桌面 | 第 3～6 节直接装，不启用 SDDM 也行 | 丢失，属正常现象 |
| 磁盘系统开机自动进桌面 | 完整走第 3～7 节 | 持久保存 |
| 把桌面固化进 ISO | 第 9 节，重建 ISO | 新 ISO 开机即带桌面 |

基础 ISO 是纯 tty 系统：包清单里**没有** X server、桌面、显示管理器或中文字体，必须自己装。KDE Plasma 体积明显大于 XFCE，Live 会话里装之前务必看第 2 节的空间。

## 2. 前置条件

- **以 root 执行**：ISO 的 `root` 密码默认为 **`root`**（`mods/02-ssh-mod` 在构建时设置，也用于 SSH 登录），登录后就是 root；基础 ISO 没有 `sudo`，命令前不要加。若用普通用户，在每条命令前加 `sudo`。
- **网络**：新 ISO 由 `systemd-networkd` + `/etc/systemd/network/20-wired.network`（`DHCP=yes`）自动配网，先 `ping -c 3 archlinux.org` 验证。不通时按 [xfce-installation.zh-CN.md](xfce-installation.zh-CN.md) 第 2 节的静态 IP 兜底。
- **磁盘余量**：Live 可写层是 tmpfs，本项目默认 `cow_spacesize=4G`（见 `args.sh`）。Plasma + KDE 应用解压后是 GB 级，先确认：

  ```
  df -h /run/archiso/cowspace
  ```

  空间不足的三种扩容方法见 [xfce-installation.zh-CN.md](xfce-installation.zh-CN.md) 坑 4。**装到磁盘的系统不受此限制**——大桌面建议在磁盘系统里装。
- **显示管理器只能启用一个**：`sddm`、`gdm`、`lightdm` 同时启用会争抢 `display-manager`，开机异常。装 KDE 前若启过别的，先 `systemctl disable` 掉。

### 假如你拉取的源是 manjaro

上面"以 root 执行、没有 sudo"是按 **archlinux** profile 的默认行为写的。如果你的 ISO 是用 `TARGET_DISTRO=manjaro` 构建的（走 `profiles/manjaro/` 的仓库），有几处必须先改，否则会一路踩坑：

**1. 用户/权限模型不同（最易踩）**：本项目的 ISO 无论 arch 还是 manjaro profile，构建时都由 `mods/02-ssh-mod` 把 root 密码设为 `root`、SSH 允许 root 密码登录，所以两个 profile 都能直接用 `root`/`root` 登录并以 root 执行（不涉及 sudo）。但上游 Manjaro 发行版的习惯是"密码普通用户 + `sudo`"、并没有空密码 root；若你用的是官方 Manjaro 装出的系统而非本仓库 ISO，本文命令要加 `sudo`（或先 `su -` 切 root）。第 4 节给 liveuser 设空密码时，仍要确认 PAM 已开 `nullok`（`mods/01-base-mod` 已加），否则空密码自动登录会被拒。

**2. 换源用 pacman-mirrors，别用 reflector**：Manjaro 镜像带的是自己的分支仓库，绝对不能套用 Arch 的 mirrorlist 或 reflector（会把库替换成 Arch 版、依赖断裂）。改源用：

```
sudo pacman-mirrors -f 5 && sudo pacman -Syu
```

**3. 双 keyring**：签名要同时载入 Arch 和 Manjaro 两套，遇 `签名无效 / NO_PUBKEY` 时执行：

```
sudo pacman-key --init
sudo pacman-key --populate archlinux manjaro
```

**4. 内核与显卡驱动走 mhwd**：内核是版本化命名（`linux66`、`linux612` 等），不要写 `pacman -S linux`；显卡驱动用 `sudo mhwd -a pci nonfree 0300`，不要手装 `nvidia`。KDE 对显卡加速敏感，虚拟机里驱动没配对容易黑屏。查内核用 `mhwd-kernel -li`。

**5. 桌面包名基本一致**：`pacman -S plasma kio-extras`（SDDM 是 `plasma` 的依赖，会自动装上，不用单独指定）。Manjaro 额外有 `manjaro-kde-settings`（官方主题，和别的 `manjaro-*-settings` 互斥，只能装一个），可选装以贴近官方外观。

**6. multilib 默认开启**：Manjaro 的 `[multilib]` 不用像 Arch 那样手动取消注释；仓库里 `community` 已并入 `extra`，见到 `.pacnew` 用 `pacdiff` 合并即可。

## 3. 安装 Plasma 与 SDDM

**分条装**。Arch 的 `pacman -S a b c` 只要一个包名写错，整笔交易回滚、一个都装不上，分条便于定位。

```
pacman -S --noconfirm xorg-server
pacman -S --noconfirm plasma-meta
pacman -S --noconfirm sddm sddm-kcm
pacman -S --noconfirm wqy-zenhei fontconfig
fc-cache -fv
```

- `plasma-meta` 是元包，装完整 Plasma（桌面外壳 + 常用 KDE 应用）。只想要最小外壳用 `plasma-desktop`（体积更小，但缺很多组件）；不想元包形式可用包组 `plasma`。
- `sddm-kcm` 是在 Plasma 系统设置里配置 SDDM 的面板（在 `plasma` 组内，显式列出来保证装上）。
- KDE 官方现在把 **Plasma Login Manager** 作为默认显示管理器；这里按传统用 SDDM，兼容性最好、虚拟机里最稳。
- 想要完整 KDE 应用套件再装 `kde-applications-meta`（体积很大）。

网络后端建议启用 NetworkManager（Plasma 的网络小程序依赖它）：

```
pacman -S --noconfirm networkmanager
systemctl enable NetworkManager.service
```

确认会话文件存在（SDDM 靠它识别 Plasma 会话）：

```
ls /usr/share/xsessions/ /usr/share/wayland-sessions/
```

应看到 `plasma.desktop`（X11）和/或 `plasmawayland.desktop`（Wayland）。

## 4. 让 liveuser 在开机时自动创建

和 Cinnamon 文档同一套机制：官方 Live CD 的 `liveuser` **不是固化在 ISO 里的**（官方 releng 的 `airootfs/etc/passwd` 只有 root），而是开机时按模板创建。这样每次启动家目录都是干净的，且把 rootfs 装到磁盘后不会残留一个空密码、免密 sudo 的用户。

**第 1 步：写创建脚本**（幂等，`id liveuser` 已存在就退出）：

```
cat > /usr/local/bin/create-liveuser <<'EOF'
#!/bin/bash
set -u
id liveuser >/dev/null 2>&1 && exit 0
useradd -m -s /bin/bash liveuser
passwd -d liveuser
usermod -aG wheel,audio,video,network,storage liveuser
echo 'liveuser ALL=(ALL:ALL) NOPASSWD: ALL' > /etc/sudoers.d/liveuser
chmod 440 /etc/sudoers.d/liveuser
EOF
chmod +x /usr/local/bin/create-liveuser
```

脚本做了四件事：建用户、设空密码、加入常用组、写免密 sudo drop-in。不想要免密 sudo 就删掉 `echo ... sudoers.d` 和 `chmod 440` 两行。

**第 2 步：写 oneshot service**。`Before` 指向的显示管理器按你实际用的改——KDE 用 `sddm.service`：

```
cat > /etc/systemd/system/create-liveuser.service <<'EOF'
[Unit]
Description=Create liveuser for Live desktop autologin
Before=sddm.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/bin/create-liveuser

[Install]
WantedBy=multi-user.target
EOF
```

**第 3 步：启用并立即验证**：

```
systemctl daemon-reload
systemctl enable create-liveuser.service
systemctl start create-liveuser.service
id liveuser
passwd -S liveuser
```

**空密码需要 PAM 允许**：新 ISO 的 `mods/01-base-mod/install.sh` 已给 `/etc/pam.d/system-auth` 和 `/etc/pam.d/login` 的 `pam_unix.so` 加了 `nullok`。旧 ISO 装出的系统补这条（注意 `\ ` 转义空格，无引号、不受输入法影响）：

```
grep -q nullok /etc/pam.d/system-auth || sed -i /pam_unix.so/s/$/\ nullok/ /etc/pam.d/system-auth
```

> 磁盘系统若不需要 liveuser，`systemctl disable --now create-liveuser.service` 即可，不会像"构建时 useradd 固化"那样删不干净。

## 5. 配置 SDDM 自动登录 liveuser

用 drop-in，不改主配置：

```
mkdir -p /etc/sddm.conf.d
cat > /etc/sddm.conf.d/autologin.conf <<'EOF'
[Autologin]
User=liveuser
Session=plasma
EOF
```

- `Session=plasma` 对应 `/usr/share/xsessions/plasma.desktop`（X11 会话，虚拟机里最稳）；想用 Wayland 会话写 `plasmawayland`。
- 会话名以本机实际文件为准：`ls /usr/share/xsessions/ /usr/share/wayland-sessions/`。
- SDDM 默认 greeter 跑在 X11，对无 3D 加速的虚拟机更友好，不用额外配置。

## 6. 启用图形启动

```
systemctl enable sddm.service
systemctl set-default graphical.target
```

`set-default graphical.target` 必须执行，否则开机仍停在 tty。

## 7. 重启验证

```
reboot
```

预期：开机后短暂显示 SDDM，随即自动进入 Plasma 桌面。打开终端验证：

```
whoami
echo $XDG_CURRENT_DESKTOP
```

应输出 `liveuser` 和 `KDE`。查版本：

```
plasmashell --version
pacman -Q plasma-meta
```

## 8. 踩坑记录

### 坑 1：显示管理器冲突，开机无图形

装 KDE 前若已启用 `lightdm` / `gdm`，再启用 `sddm` 会出现 `Failed to enable unit` 或开机图形异常。同一时刻只能有一个 DM：

```
systemctl disable lightdm.service gdm.service 2>/dev/null || true
systemctl enable sddm.service
```

若报 `Failed to execute operation: File exists`，是旧 DM 的 `display-manager.service` 软链残留，`systemctl disable` 旧服务后再启用。

### 坑 2：SDDM 报 `enabled` 却起不来 / 黑屏只有光标

- 先确认 liveuser 已由 service 创建（`id liveuser`），并确认 service 里有 `Before=sddm.service`——用户没建好时 greeter 会失败。
- 看日志：`journalctl -u sddm.service`；greeter 详细报错常在 SDDM 的日志和 `/var/log/sddm.log`。
- 黑屏带光标常见于**磁盘空间不足**，先 `df -h`；提示 `sddm-greeter` 崩溃时尤其要查。
- 前台调试：`systemctl stop sddm.service` 后 `sddm --test-mode`（或 `sddm-greeter-qt6 --test-mode --theme /usr/share/sddm/themes/breeze`）。

### 坑 3：虚拟机里分辨率低、只有 800×600

VBox/QEMU 下 `kscreen` 可能限制分辨率。VBox 把显示控制器换成 **VBoxSVGA**（不是 VMSVGA），QEMU 用 **Virtio**（不是 QXL）；必要时在 `/etc/X11/xorg.conf.d/` 设 `PreferredMode`。装 `virtualbox-guest-utils`（VBox）或 `spice-vdagent`（QEMU/SPICE）并启用服务，可改善分辨率自适应与剪贴板。

### 坑 4：Plasma 卡在软件渲染、动画很慢

无 3D 加速时 Plasma 会退到 llvmpipe 软件渲染，能进桌面但卡顿。用 X11 会话（`Session=plasma`）比 Wayland 更稳；临时关合成器 `Alt+Shift+F12`。这是环境限制，不是配置错误。

### 坑 5：自动登录没生效，停在 SDDM 界面

按顺序查：

```
id liveuser
systemctl status create-liveuser.service
cat /etc/sddm.conf.d/autologin.conf
systemctl status sddm.service
```

- 无 liveuser → 按第 4 节第 3 步启用创建 service；`failed` 时看 `journalctl -u create-liveuser.service`（常见是脚本没执行位）。
- 用户有但 SDDM 先跑 → service 缺 `Before=sddm.service`，补上后 `systemctl daemon-reload`。
- drop-in 拼错 → 重写第 5 节；`User` / `Session` 区分大小写。

### 坑 6：Live 会话里装的桌面重启后消失

Live ISO 固有行为，不是 bug。要长期存在，用 `test/install-iso-to-disk.sh` 装到磁盘（第 3～7 节在磁盘系统里执行），或按第 9 节固化进 ISO。

## 9. 固化进 ISO

在 `profiles/archlinux/packages.x86_64`（Manjaro 用对应 profile 的包清单）加入：

```
xorg-server
plasma-meta
sddm
sddm-kcm
networkmanager
wqy-zenhei
fontconfig
```

然后重建。要让新 ISO 开机自动以 liveuser 登录，还需要把第 4、5 节的配置固化——包清单只装包，不会写脚本、service 和 drop-in：

1. 执行 `make chroot` 进入 chroot；
2. 按第 4 节第 1、2 步写 `/usr/local/bin/create-liveuser` 和 `/etc/systemd/system/create-liveuser.service`，并执行第 3 步的 `systemctl daemon-reload` + `systemctl enable create-liveuser.service`；按第 5 节写 `/etc/sddm.conf.d/autologin.conf`；
3. `id liveuser` 此时应**无输出**——这是对的，用户留给开机时由 service 创建；
4. `exit` 退出 chroot，再 `make iso` 重新打包。

`mods/01-base-mod` 已预建 lightdm 用户和 PAM `nullok`，PAM 部分不用重复。注意体积：Plasma + KDE 应用让 ISO 明显变大，追求精简可用 `plasma-desktop` 替代 `plasma-meta`、去掉 `sddm-kcm`。装完想改 ISO 名称/版本，见 [iso-recustomize.zh-CN.md](iso-recustomize.zh-CN.md)。

## 10. 验证清单

- [ ] `ping -c 3 archlinux.org` 通
- [ ] `df -h /run/archiso/cowspace`（Live 临时安装时）余量足够
- [ ] 四条 `pacman -S` 无 `target not found`
- [ ] `ls /usr/share/xsessions/ /usr/share/wayland-sessions/` 有 `plasma.desktop`
- [ ] `systemctl is-enabled create-liveuser.service` 为 `enabled`，脚本有执行位；固化时 `id liveuser` 无输出
- [ ] `/etc/sddm.conf.d/autologin.conf` 为 `[Autologin]` + `User=liveuser` + `Session=plasma`
- [ ] 开机后 `id liveuser` 有输出，`systemctl is-active sddm.service` 为 `active`
- [ ] 重启后自动进桌面，`whoami` 为 `liveuser`、`echo $XDG_CURRENT_DESKTOP` 为 `KDE`
- [ ] `plasmashell --version` 有版本输出，桌面中文正常

## 快速安装命令合集（整段复制，一次回车）

如果你已确认网络可用、且是在 **chroot 内**（`make chroot` 进去后，或 `arch-chroot` 进磁盘系统），把下面**整个代码块**全选复制、粘贴到提示符后按一次回车即可。它依次完成：装包 → 切 NetworkManager → 建开机自动创建的 liveuser → 配 SDDM 自动登录 → 启用图形启动。所有步骤幂等，重跑安全。

- 代码块用 `bash <<'EOF'` 包住：粘贴后 bash 会一次性执行里面全部命令，中途无需再按键。
- **复制粘贴不经过输入法**，代码里的引号、`[Seat:*]` / `[Autologin]` / `[daemon]` 里的 `*` 等不会被转成全角，放心整段贴；若习惯在 VBox 控制台逐字手敲，则改用正文的无引号短命令。
- 核心包装不上会**立即停**（`set -e`），方便定位。
- Plasma 体积较大；想要更小外壳把 `plasma-meta` 换成 `plasma-desktop`（此时可去掉 `sddm-kcm`）。

```
bash <<'EOF'
set -e

# 1) 核心包（Arch 与 Manjaro 通用；Manjaro 请先在普通系统里 sudo pacman -Syu）
pacman -S --noconfirm xorg-server
pacman -S --noconfirm plasma-meta
pacman -S --noconfirm sddm sddm-kcm
pacman -S --noconfirm networkmanager
fc-cache -fv

# 2) 网络管理交给 NetworkManager（桌面网络面板需要）
systemctl enable NetworkManager.service
systemctl disable systemd-networkd.service || true
rm -f /etc/systemd/network/20-wired.network

# 3) 开机自动创建 liveuser（幂等，不固化用户进 ISO）
cat > /usr/local/bin/create-liveuser <<'CL'
#!/bin/bash
id liveuser >/dev/null 2>&1 && exit 0
useradd -m -s /bin/bash liveuser
passwd -d liveuser
usermod -aG wheel,audio,video,network,storage liveuser
echo 'liveuser ALL=(ALL:ALL) NOPASSWD: ALL' > /etc/sudoers.d/liveuser
chmod 440 /etc/sudoers.d/liveuser
CL
chmod +x /usr/local/bin/create-liveuser

cat > /etc/systemd/system/create-liveuser.service <<'SV'
[Unit]
Description=Create liveuser for Live desktop autologin
Before=sddm.service
[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/bin/create-liveuser
[Install]
WantedBy=multi-user.target
SV

# 4) SDDM 自动登录 + 图形启动
mkdir -p /etc/sddm.conf.d
cat > /etc/sddm.conf.d/autologin.conf <<'LD'
[Autologin]
User=liveuser
Session=plasma
LD
systemctl daemon-reload
systemctl enable create-liveuser.service
systemctl enable sddm.service
systemctl set-default graphical.target

# 5) 验证
ls /usr/share/xsessions/plasma.desktop
systemctl is-active sddm.service
echo "=== Desktop ready. Type 'exit', then run 'make iso' (or reboot). ==="
EOF
```

若粘贴后报 `$'\r': command not found` 或 `set: -\r 无效选项`，说明剪贴板带进了 Windows 的 CRLF 行尾：把命令逐行手敲（用正文短命令），或先执行 `printf %s "$(cat)" | sed 's/\r$//'` 处理后重试。这是 Windows 复制到 Linux 终端的通用坑，与脚本无关。

若你的 ISO 是**从 SSH 连进去的磁盘系统**而非 chroot，把每处 `pacman -S` 和 `systemctl` 前加 `sudo`（若已按装盘流程锁定 root、改用普通用户）；ISO 的 Live 环境直接用 root，不用加。
