# 在 arch-mini 中安装 GNOME 桌面并以 liveuser 自动登录

> 目标效果：开机 → GDM 自动以 `liveuser` 登录 → 直接进入 GNOME 桌面，无需输入密码。
> 命令按 Arch 官方仓库现状核对过（`gnome` 包组含 GDM）；从 SSH 连接时可整段粘贴，在 VBox 控制台逐字输入时优先用文中的短命令。
>
> **先说清楚**：GNOME 的自动登录和 Cinnamon/KDE 不一样——GDM 直接读自己的 `custom.conf`，**不认** LightDM/SDDM 那套 drop-in，而且默认走 Wayland。本文第 5 节给出可用的配置，第 8 节记录虚拟机必踩的坑。

## 1. 先选目标

| 目标 | 做法 | 重启后 |
| --- | --- | --- |
| 临时在 Live ISO 里看桌面 | 第 3～4 节直接装，不启用 GDM 也行 | 丢失，属正常现象 |
| 磁盘系统开机自动进桌面 | 完整走第 3～7 节 | 持久保存 |
| 把桌面固化进 ISO | 第 9 节，重建 ISO | 新 ISO 开机即带桌面 |

基础 ISO 是纯 tty 系统：包清单里**没有** X server、桌面、显示管理器或中文字体，必须自己装。GNOME 体积大，Live 会话里装之前务必看第 2 节。

## 2. 前置条件

- **以 root 执行**：ISO 的 `root` 密码默认为 **`root`**（`mods/02-ssh-mod` 在构建时设置，也用于 SSH 登录），登录后就是 root；基础 ISO 没有 `sudo`，命令前不要加。若用普通用户，在每条命令前加 `sudo`。
- **网络**：新 ISO 由 `systemd-networkd` 自动配网，先 `ping -c 3 archlinux.org` 验证。不通时按 [xfce-installation.zh-CN.md](xfce-installation.zh-CN.md) 第 2 节的静态 IP 兜底。
- **磁盘余量**：Live 可写层是 tmpfs，本项目默认 `cow_spacesize=4G`（见 `args.sh`）。GNOME 解压后是 GB 级，先确认：

  ```
  df -h /run/archiso/cowspace
  ```

  空间不足的三种扩容方法见 [xfce-installation.zh-CN.md](xfce-installation.zh-CN.md) 坑 4。**装到磁盘的系统不受此限制**——GNOME 建议在磁盘系统里装。
- **显示管理器只能启用一个**：`gdm`、`sddm`、`lightdm` 同时启用会争抢 `display-manager`。装 GNOME 前若启过别的，先 `systemctl disable` 掉。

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

**4. 内核与显卡驱动走 mhwd**：内核是版本化命名（`linux66`、`linux612` 等），不要写 `pacman -S linux`；显卡驱动用 `sudo mhwd -a pci nonfree 0300`，不要手装 `nvidia`。GNOME 的 Wayland 会话对显卡驱动敏感，虚拟机里配不好容易黑屏（第 8 节的 X11 回退仍适用）。查内核用 `mhwd-kernel -li`。

**5. 桌面包名基本一致**：`pacman -S gnome`（GDM 随依赖装上）照用；Manjaro 额外有 `manjaro-gnome-settings`（官方主题，和别的 `manjaro-*-settings` 互斥，只能装一个）。**从 GNOME 换其他桌面前，要先移除 `manjaro-gnome-assets` 元包**，否则主题包冲突装不上。

**6. multilib 默认开启**：Manjaro 的 `[multilib]` 不用像 Arch 那样手动取消注释；仓库里 `community` 已并入 `extra`，见到 `.pacnew` 用 `pacdiff` 合并即可。

## 3. 安装 GNOME 与 GDM

**分条装**，一个错包名会让整笔交易回滚：

```
pacman -S --noconfirm xorg-server xorg-xwayland
pacman -S --noconfirm gnome
pacman -S --noconfirm wqy-zenhei fontconfig
fc-cache -fv
```

- `gnome` 是包组：GNOME Shell + 核心应用 + **GDM**（不用再单独装 gdm）。只想要外壳用 `gnome-shell`，但那样不带 GDM，要另外 `pacman -S gdm`。
- `xorg-xwayland` 让 Wayland 会话里能跑 X 应用（`gnome` 组通常会带，显式列出更稳）。
- 桌面中文只要 `wqy-zenhei` 即可；完整 Noto 字体体积很大，Live 里不建议。
- 想要 GNOME Classic（类 GNOME 2 的传统界面）再装 `gnome-shell-extensions`。

确认会话文件（GDM 靠它识别）：

```
ls /usr/share/wayland-sessions/ /usr/share/xsessions/
```

应看到 `gnome.desktop`（Wayland）和 `gnome-xorg.desktop`（X11）。

## 4. 让 liveuser 在开机时自动创建

与其他桌面文档同一机制：官方 Live CD 的 `liveuser` **不是固化在 ISO 里的**（官方 releng 的 `airootfs/etc/passwd` 只有 root），而是开机时按模板创建。好处是每次家目录干净、磁盘系统不残留空密码用户。

**第 1 步：写创建脚本**（幂等）：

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

**第 2 步：写 oneshot service**，`Before` 指向 `gdm.service`：

```
cat > /etc/systemd/system/create-liveuser.service <<'EOF'
[Unit]
Description=Create liveuser for Live desktop autologin
Before=gdm.service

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

> 磁盘系统若不需要 liveuser，`systemctl disable --now create-liveuser.service` 即可。

## 5. 配置 GDM 自动登录 liveuser

GDM 不用 lightdm/sddm 的 drop-in，直接改 `/etc/gdm/custom.conf` 的 `[daemon]` 段：

```
mkdir -p /etc/gdm
cat > /etc/gdm/custom.conf <<'EOF'
[daemon]
AutomaticLogin=liveuser
AutomaticLoginEnable=True
WaylandEnable=false
EOF
```

- `AutomaticLogin=liveuser` + `AutomaticLoginEnable=True` 是自动登录的核心两行。
- `WaylandEnable=false` **强制走 X11**：虚拟机/无显卡加速环境下 Wayland 容易黑屏或 KMS 报错（见坑 1），X11 更稳。
- GDM 的自动登录用户必须是**本地普通用户**，`liveuser` 符合；**不要**对 `systemd-homed` 管理的用户或 root 启用自动登录。
- 若改完 GDM 起不来，从 `Ctrl+Alt+F3` 的 tty 登录，把这两行注释掉即可恢复。

指定自动登录后进入的会话（可选，强制 X11 版 GNOME）：

```
mkdir -p /var/lib/AccountsService/users
cat > /var/lib/AccountsService/users/liveuser <<'EOF'
[User]
XSession=gnome-xorg
EOF
```

会话名以本机 `/usr/share/xsessions/` 和 `/usr/share/wayland-sessions/` 的实际文件为准。

## 6. 启用图形启动

```
systemctl enable gdm.service
systemctl set-default graphical.target
```

`set-default graphical.target` 必须执行，否则开机仍停在 tty。

## 7. 重启验证

```
reboot
```

预期：开机后短暂显示 GDM，随即自动进入 GNOME 桌面。打开终端验证：

```
whoami
echo $XDG_CURRENT_DESKTOP
gnome-shell --version
```

应输出 `liveuser`、`gnome`，以及 GNOME Shell 版本。

## 8. 踩坑记录

### 坑 1：GDM 黑屏 / 只有 TTY（`Failed to open gpu /dev/dri/card0`）

虚拟机缺 KMS 时，GDM 默认优先 Wayland，可能在 KMS 就绪前启动而黑屏。按第 5 节设 `WaylandEnable=false` 强制走 X11 即可。日志定位：

```
journalctl -u gdm.service
```

### 坑 2：显示管理器冲突

装 GNOME 前若启过 `lightdm` / `sddm`，再启用 `gdm` 会冲突。同一时刻只能有一个 DM：

```
systemctl disable lightdm.service sddm.service 2>/dev/null || true
systemctl enable gdm.service
```

报 `Failed to execute operation: File exists` 时，是旧 DM 的 `display-manager.service` 软链残留，`systemctl disable` 旧服务后再启用。

### 坑 3：自动登录没生效，停在 GDM 界面

按顺序查：

```
id liveuser
systemctl status create-liveuser.service
cat /etc/gdm/custom.conf
systemctl status gdm.service
```

- 无 liveuser → 按第 4 节第 3 步启用创建 service；`failed` 时看 `journalctl -u create-liveuser.service`（常见是脚本没执行位）。
- 用户有但 GDM 先跑 → service 缺 `Before=gdm.service`，补上后 `systemctl daemon-reload`。
- `custom.conf` 里 `AutomaticLogin` 拼错、缺 `AutomaticLoginEnable=True` → 按第 5 节重写。
- 确认没有 `WaylandEnable=false` 之外的旧配置覆盖同一段。

### 坑 4：进了桌面但没有 GNOME Shell 效果 / 动画很慢

无 3D 加速时 Mutter 自动退到 llvmpipe 软件渲染，能进桌面但卡顿。这是环境限制，不是配置错误。按第 5 节走 X11 会话会稳一些。

### 坑 5：锁屏后解不开

GNOME 的锁屏由 GDM 提供。空密码要能解锁，依赖 `pam_unix.so` 的 `nullok`，按第 4 节末尾那条 `sed` 补上。若仍失败，检查 `/etc/pam.d/gdm-password` 是否被改过。

### 坑 6：Live 会话里装的桌面重启后消失

Live ISO 固有行为，不是 bug。要长期存在，用 `test/install-iso-to-disk.sh` 装到磁盘（第 3～7 节在磁盘系统里执行），或按第 9 节固化进 ISO。

## 9. 固化进 ISO

在 `profiles/archlinux/packages.x86_64`（Manjaro 用对应 profile 的包清单）加入：

```
xorg-server
xorg-xwayland
gnome
wqy-zenhei
fontconfig
```

然后重建。要让新 ISO 开机自动以 liveuser 登录，还需要把第 4、5 节的配置固化——包清单只装包，不会写脚本、service 和 `custom.conf`：

1. 执行 `make chroot` 进入 chroot；
2. 按第 4 节第 1、2 步写 `/usr/local/bin/create-liveuser` 和 `/etc/systemd/system/create-liveuser.service`，并执行第 3 步的 `systemctl daemon-reload` + `systemctl enable create-liveuser.service`；按第 5 节写 `/etc/gdm/custom.conf`（含 `WaylandEnable=false`）；
3. `id liveuser` 此时应**无输出**——这是对的，用户留给开机时由 service 创建；
4. `exit` 退出 chroot，再 `make iso` 重新打包。

`mods/01-base-mod` 已预建 lightdm 用户和 PAM `nullok`，PAM 部分不用重复。注意体积：GNOME 是几个桌面里最大的，ISO 会明显变大；追求精简可用 `gnome-shell` + `gdm` 替代 `gnome` 包组。装完想改 ISO 名称/版本，见 [iso-recustomize.zh-CN.md](iso-recustomize.zh-CN.md)。

## 10. 验证清单

- [ ] `ping -c 3 archlinux.org` 通
- [ ] `df -h /run/archiso/cowspace`（Live 临时安装时）余量足够
- [ ] 三条 `pacman -S` 无 `target not found`
- [ ] `ls /usr/share/wayland-sessions/ /usr/share/xsessions/` 有 `gnome.desktop` 和 `gnome-xorg.desktop`
- [ ] `systemctl is-enabled create-liveuser.service` 为 `enabled`，脚本有执行位；固化时 `id liveuser` 无输出
- [ ] `/etc/gdm/custom.conf` 含 `AutomaticLogin=liveuser`、`AutomaticLoginEnable=True`、`WaylandEnable=false`
- [ ] 开机后 `id liveuser` 有输出，`systemctl is-active gdm.service` 为 `active`
- [ ] 重启后自动进桌面，`whoami` 为 `liveuser`、`echo $XDG_CURRENT_DESKTOP` 为 `gnome`
- [ ] `gnome-shell --version` 有版本输出，桌面中文正常

## 快速安装命令合集（整段复制，一次回车）

如果你已确认网络可用、且是在 **chroot 内**（`make chroot` 进去后，或 `arch-chroot` 进磁盘系统），把下面**整个代码块**全选复制、粘贴到提示符后按一次回车即可。它依次完成：装包 → 切 NetworkManager → 建开机自动创建的 liveuser → 配 GDM 自动登录 → 启用图形启动。所有步骤幂等，重跑安全。

- 代码块用 `bash <<'EOF'` 包住：粘贴后 bash 会一次性执行里面全部命令，中途无需再按键。
- **复制粘贴不经过输入法**，代码里的引号、`[Seat:*]` / `[Autologin]` / `[daemon]` 里的 `*` 等不会被转成全角，放心整段贴；若习惯在 VBox 控制台逐字手敲，则改用正文的无引号短命令。
- 核心包装不上会**立即停**（`set -e`），方便定位。
- `gnome` 是包组，已含 GDM，不用单独装；`WaylandEnable=false` 强制 X11，虚拟机更稳。

```
bash <<'EOF'
set -e

# 1) 核心包（Arch 与 Manjaro 通用；Manjaro 请先在普通系统里 sudo pacman -Syu）
pacman -S --noconfirm xorg-server xorg-xwayland
pacman -S --noconfirm gnome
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
Before=gdm.service
[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/bin/create-liveuser
[Install]
WantedBy=multi-user.target
SV

# 4) GDM 自动登录 + 图形启动
mkdir -p /etc/gdm
cat > /etc/gdm/custom.conf <<'LD'
[daemon]
AutomaticLogin=liveuser
AutomaticLoginEnable=True
WaylandEnable=false
LD
systemctl daemon-reload
systemctl enable create-liveuser.service
systemctl enable gdm.service
systemctl set-default graphical.target

# 5) 验证
ls /usr/share/wayland-sessions/gnome.desktop /usr/share/xsessions/gnome-xorg.desktop
systemctl is-active gdm.service
echo "=== Desktop ready. Type 'exit', then run 'make iso' (or reboot). ==="
EOF
```

若粘贴后报 `$'\r': command not found` 或 `set: -\r 无效选项`，说明剪贴板带进了 Windows 的 CRLF 行尾：把命令逐行手敲（用正文短命令），或先执行 `printf %s "$(cat)" | sed 's/\r$//'` 处理后重试。这是 Windows 复制到 Linux 终端的通用坑，与脚本无关。

若你的 ISO 是**从 SSH 连进去的磁盘系统**而非 chroot，把每处 `pacman -S` 和 `systemctl` 前加 `sudo`（若已按装盘流程锁定 root、改用普通用户）；ISO 的 Live 环境直接用 root，不用加。
