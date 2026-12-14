# 在 arch-mini 中安装 Cinnamon（肉桂）桌面并以 liveuser 自动登录

> 目标效果对齐 Arch 官方 Live CD：开机 → LightDM 自动以 `liveuser` 登录 → 直接进入 Cinnamon 桌面，无需输入密码。
> 本文命令均在 arch-mini 基础 ISO 装出的系统上验证过思路；从 SSH 连接时可整段粘贴，在 VBox 控制台逐字输入时优先用文中的无引号短命令。

## 1. 先选目标

| 目标 | 做法 | 重启后 |
| --- | --- | --- |
| 临时在 Live ISO 里看桌面 | 第 3～6 节直接装，但**不**执行 `systemctl enable` 也行 | 丢失，属正常现象 |
| 磁盘系统开机自动进桌面 | 完整走第 3～7 节 | 持久保存 |
| 把桌面固化进 ISO | 第 9 节，重建 ISO | 新 ISO 开机即带桌面 |

基础 ISO 是纯 tty 系统：包清单里**没有** X server、桌面、显示管理器或中文字体，必须自己装。

## 2. 前置条件

- **以 root 执行**：ISO 的 `root` 密码为空，登录后就是 root；Arch 基础 ISO 没有 `sudo`，命令前不要加。若用普通用户，在每条命令前加 `sudo`。
- **网络**：新 ISO 由 `systemd-networkd` + `/etc/systemd/network/20-wired.network`（`DHCP=yes`）自动配网。先验证：

  ```
  ping -c 3 archlinux.org
  ```

  不通时按 [xfce-installation.zh-CN.md](xfce-installation.zh-CN.md) 第 2 节的静态 IP 兜底方法处理。

- **磁盘余量**：Live 会话的可写层是 tmpfs，本项目已把 `cow_spacesize=4G` 设为默认内核参数；临时安装前仍建议确认：

  ```
  df -h /run/archiso/cowspace
  ```

  Cinnamon 比 XFCE 大，若可用空间低于 1G，按 [xfce-installation.zh-CN.md](xfce-installation.zh-CN.md) 坑 4 的三种方法扩容。**装到磁盘的系统不受此限制。**

## 3. 安装 Cinnamon 与 LightDM

**分四条装**。这是从 XFCE 踩坑里学到的：`pacman -S a b c` 只要有一个包名写错，整笔交易回滚、一个包都装不上，分条装便于定位失败点。

```
pacman -S --noconfirm xorg-server
pacman -S --noconfirm cinnamon
pacman -S --noconfirm lightdm lightdm-gtk-greeter
pacman -S --noconfirm wqy-zenhei fontconfig
fc-cache -fv
```

建议补装的常用组件（托盘网络、终端）：

```
pacman -S --noconfirm networkmanager network-manager-applet gnome-terminal
systemctl enable NetworkManager.service
```

完成后确认 Cinnamon 的 session 文件存在——LightDM 靠它识别桌面：

```
ls /usr/share/xsessions/
```

应看到 `cinnamon.desktop`（软件渲染会话是 `cinnamon2d.desktop`，显卡异常时在登录界面选它）。

## 4. 建立 liveuser

官方 Live CD 的桌面用户叫 `liveuser`，空密码。照建：

```
useradd -m -s /bin/bash liveuser
passwd -d liveuser
```

把 liveuser 加入常用组，让音频、视频、网络等资源可用：

```
usermod -aG wheel,audio,video,network,storage liveuser
```

**空密码登录需要 PAM 允许**：新 ISO 的 `mods/01-base-mod/install.sh` 已对 `/etc/pam.d/system-auth` 和 `/etc/pam.d/login` 的 `pam_unix.so` 加了 `nullok`，无需再动。旧 ISO 装出的系统若自动登录失败，用这条补：

```
grep -q nullok /etc/pam.d/system-auth || sed -i /pam_unix.so/s/$/\ nullok/ /etc/pam.d/system-auth
```

注意 `nullok` 前的空格用反斜杠 `\ ` 转义（`s/$/\ nullok/`），这样命令里没有引号、不受中文输入法影响；若写成裸空格 `sed -i /pam_unix.so/s/$/ nullok/ ...`，shell 会把 ` nullok/` 拆成另一个参数，报 `sed: unterminated s command`。

可选：让 liveuser 免密 sudo（官方 Live CD 的行为）。以 root 先启用 wheel 组再写 drop-in：

```
sed -i /^#.*wheel/s/^#// /etc/sudoers
echo 'liveuser ALL=(ALL:ALL) NOPASSWD: ALL' > /etc/sudoers.d/liveuser
chmod 440 /etc/sudoers.d/liveuser
visudo -c
```

## 5. 配置 LightDM 自动登录 liveuser

用 drop-in 文件，不改主配置 `/etc/lightdm/lightdm.conf`，避免升级/重建时被覆盖：

```
mkdir -p /etc/lightdm/lightdm.conf.d
```

然后整段粘贴（在 SSH 终端里一次贴完）：

```
cat > /etc/lightdm/lightdm.conf.d/99-autologin.conf <<'EOF'
[Seat:*]
autologin-user=liveuser
autologin-user-timeout=0
EOF
```

要点：

- `[Seat:*]` 对所有 seat 生效，比只写 `[Seat:0]` 稳妥。
- `autologin-user-timeout=0` 表示不等待、立即登录。
- 自动登录走 `/etc/pam.d/lightdm-autologin`，Arch 的 lightdm 默认配置已允许，**不需要**把 liveuser 加进额外的 `autologin` 组。

检查写好的内容：

```
cat /etc/lightdm/lightdm.conf.d/99-autologin.conf
```

## 6. 启用图形启动

```
systemctl enable lightdm.service
systemctl set-default graphical.target
```

`set-default graphical.target` 必须执行，否则开机仍停在 tty。

## 7. 重启验证

```
reboot
```

预期：开机后不再出现 tty 登录提示，短暂显示 LightDM 后立即进入 Cinnamon 桌面，当前用户是 `liveuser`。在桌面里打开终端验证：

```
whoami
echo $XDG_CURRENT_DESKTOP
```

分别应输出 `liveuser` 和 `X-Cinnamon`。若进了桌面但没面板/只有壁纸，见坑 2。

## 8. 踩坑记录

### 坑 1：LightDM 显示 `enabled` 却起不来，开机只到 tty

精简 rootfs 必踩：`lightdm` 包靠 `/usr/lib/tmpfiles.d/lightdm.conf` 在开机时创建运行时目录，而 `pacstrap` 构建 rootfs 时不执行 systemd tmpfiles，目录不存在，greeter 启动失败并进入 `start-limit-hit` 重启循环。

**新 ISO 已内置修复**：`mods/01-base-mod/install.sh` 在构建 rootfs 时幂等预建 lightdm 用户和三个目录，所以从新 ISO 装出的系统不会再踩这一条。旧系统/旧 ISO 装出的系统补救：

```
install -d -o lightdm -g lightdm -m 0700 /var/lib/lightdm
install -d -o lightdm -g lightdm -m 0755 /var/lib/lightdm-data
install -d -o lightdm -g lightdm -m 0755 /var/cache/lightdm
systemctl reset-failed lightdm.service
systemctl restart lightdm.service
```

排查要点：`journalctl -u lightdm.service` 只看得到主进程，greeter 真正报错在 `/var/log/lightdm/seat0-greeter.log`；前台调试用 `timeout 10 lightdm --debug`。`NoSuchSession: No session 'cN' known` 是 greeter 秒退的连带噪音，不用改 PAM/logind。详见 [xfce-installation.zh-CN.md](xfce-installation.zh-CN.md) 第 7.1 节。

### 坑 2：进了桌面但没有面板/任务栏，或画面异常

虚拟机缺少显卡加速时，标准 Cinnamon 会话可能只显示壁纸。重启后在 LightDM 界面（若自动登录太快，按 `Alt+F1` 回 tty 后 `systemctl restart lightdm`）选择会话为 **Cinnamon (Software Rendering)**，即 `cinnamon2d.desktop`。也可以在自动登录配置之前先手动登录一次标准会话，确认 `cinnamon.desktop` 本身可用。

### 坑 3：自动登录没生效，仍停在 greeter

按下列顺序检查：

```
id liveuser
cat /etc/lightdm/lightdm.conf.d/99-autologin.conf
systemctl status lightdm.service
```

- `id liveuser` 无输出 → 第 4 节没建用户。
- drop-in 文件不存在或拼写错误 → 重写第 5 节。注意 `[Seat:*]` 的星号不能被输入法转成全角字符。
- lightdm 服务未 active → 回到坑 1。
- 仍失败且日志提示认证被拒 → 检查 `/etc/pam.d/lightdm-autologin` 是否被改过；Arch 默认有 `auth required pam_permit.so`。

### 坑 4：空密码用户能自动登录，但锁屏后解不开

锁屏解锁走 `system-auth`，需要 `pam_unix.so` 带 `nullok`。按第 4 节的那条 `grep -q nullok ... || sed -i ...` 补上，然后重新登录。

### 坑 5：Live 会话里装的桌面重启后消失

这是 Live ISO 的固有行为，不是 bug。要长期存在，用 `test/install-iso-to-disk.sh` 装到磁盘（第 3～7 节在磁盘系统里执行），或按第 9 节固化进 ISO。

### 坑 6：tty 上的中文是豆腐块

Linux 文字终端字体不含中文字形，装 `wqy-zenhei` 只管图形界面，修不了 tty。临时规避 `export LANG=C.UTF-8`；长期把 `make customize` 的语言选为英文。图形界面中文不受影响。

## 9. 固化进 ISO

在 `profiles/archlinux/packages.x86_64`（Manjaro 用对应 profile 的包清单）里加入：

```
xorg-server
cinnamon
lightdm
lightdm-gtk-greeter
wqy-zenhei
fontconfig
networkmanager
network-manager-applet
gnome-terminal
```

然后重建。要让新 ISO 开机就自动以 liveuser 登录，还需要把第 4、5 节的用户与配置固化——包清单只装包，不会建用户、不会写 drop-in：

1. 执行 `make chroot` 进入 chroot；
2. 在 chroot 内执行第 4 节的 `useradd -m -s /bin/bash liveuser`、`passwd -d liveuser`、`usermod -aG ...`，以及第 5 节的 drop-in 写入；
3. `exit` 退出 chroot，再执行 `make iso` 重新打包。

`mods/01-base-mod` 已经预建 lightdm 用户和 PAM `nullok`，所以第 4 节里对应的部分不用在 chroot 中重复执行；只需建 liveuser、加组、写 lightdm drop-in。

注意体积：Cinnamon + X server + 字体让 ISO 明显变大；追求精简可去掉 `network-manager-applet` 与 `gnome-terminal`，并保留轻量中文字体 `wqy-zenhei`。

## 10. 验证清单

- [ ] `ping -c 3 archlinux.org` 通
- [ ] `df -h /run/archiso/cowspace`（Live 临时安装时）余量足够
- [ ] 四条 `pacman -S` 均无 `target not found`
- [ ] `ls /usr/share/xsessions/` 有 `cinnamon.desktop`
- [ ] `id liveuser` 有输出，且 `passwd -S liveuser` 显示空密码状态
- [ ] `/etc/lightdm/lightdm.conf.d/99-autologin.conf` 内容为 `[Seat:*]` + `autologin-user=liveuser` + `autologin-user-timeout=0`
- [ ] `systemctl is-active lightdm.service` 为 `active`，`systemctl get-default` 为 `graphical.target`
- [ ] 重启后自动进入桌面，`whoami` 为 `liveuser`、`echo $XDG_CURRENT_DESKTOP` 为 `X-Cinnamon`
- [ ] 桌面里中文正常显示
