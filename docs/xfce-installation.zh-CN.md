# 在 arch-mini Live ISO 中安装 XFCE 与中文字体

> 适用对象：在 VirtualBox / QEMU 中启动 arch-mini 基础 ISO 后，想临时获得图形桌面与中文显示的用户；以及需要把桌面固化进 ISO 的定制者。
> 本文记录的都是实际踩过的坑，命令均在当前 ISO（root 空密码登录、systemd-networkd 自动配网）中验证过思路。

## 1. 先理清两种目标

| 目标 | 做法 | 重启后 |
| --- | --- | --- |
| 临时在 Live 里看桌面 | 在 Live shell 里 `pacman -S` 安装，本文第 3 节 | 丢失，属正常现象 |
| 让 ISO 开机自带桌面 | 把包加进 `profiles/<distro>/packages.<arch>` 后重建，本文第 6 节 | 固化在 squashfs 中 |

基础 ISO 是纯 tty 系统：包清单里**没有** X server、XFCE、显示管理器或中文字体，所以必须自己装。

## 2. 前置条件

- **root 登录**：ISO 的 `root` 密码为空，登录后就是 root。Arch 里不需要 `sudo`，命令前不要加。
- **网络**：新构建的 ISO 由 `systemd-networkd` + `/etc/systemd/network/20-wired.network`（`DHCP=yes`）自动拿 IP 和 DNS。先验证：

  ```
  ping -c 3 archlinux.org
  ```

  若不通，旧 ISO 里 `dhcpcd` / `printf` 可能不可用，用静态 IP 兜底（VBox NAT 网段 `10.0.2.0/24`、网关 `10.0.2.2`）：

  ```
  ip addr add 10.0.2.15/24 dev enp0s3
  ip route add default via 10.0.2.2 dev enp0s3
  echo 'nameserver 10.0.2.3' > /etc/resolv.conf
  echo 'nameserver 223.5.5.5' >> /etc/resolv.conf
  ```

- **磁盘余量**：Live 根分区是 **tmpfs（内存盘）**，默认只有物理内存的一半。装大包前先看：

  ```
  df -h /
  ```

  VBox 只给 1–2 GB 内存时，可写层可能只有几百 MB，`noto-fonts-cjk` 这种大包会撑爆。要么加内存到 4 GB 以上，要么用第 3 节的轻量字体方案。

## 3. 正确的安装命令（临时桌面）

分三步装，便于定位失败点：

```
pacman -S --noconfirm xorg-server xorg-xinit
pacman -S --noconfirm xfce4
pacman -S --noconfirm wqy-zenhei fontconfig
fc-cache -fv
```

然后启动：

```
echo 'exec startxfce4' > ~/.xinitrc
startx
```

可选：
- 想要任务管理器、面板插件等：`pacman -S xfce4-goodies`
- 想要完整 Noto 字体（体积大，需 4 GB+ 内存）：`pacman -S noto-fonts noto-fonts-cjk noto-fonts-emoji ttf-dejavu`
- 若 XFCE 组件报 polkit / D-Bus 权限错误，改用普通用户启动：

  ```
  useradd -m liveuser
  echo 'exec startxfce4' > /home/liveuser/.xinitrc
  chown liveuser:liveuser /home/liveuser/.xinitrc
  su - liveuser
  startx
  ```

## 4. 踩坑记录

### 坑 1：`pacman` 一个错包名会让整笔交易全部回滚

最开始执行的是一条包含多个包的长命令，其中 `dbus-x11` 不存在，结果 `error: target not found: dbus-x11`，**连同 `xorg`、`xfce4`、字体在内一个包都没装上**。这是后面一连串“找不到命令/文件”的总根源。

要点：`pacman -S a b c` 只要其中任意一个目标不存在，整笔交易中止，其他包也不会安装。看到 `target not found` 先修包名，不要以为其他包装上了。

### 坑 2：Arch 官方源没有 `dbus-x11`

`dbus-x11` 是 Debian / Ubuntu 的包名，Arch 官方仓库里搜不到（`dbus-x11`、`dbus-launch` 都是 0 结果）。Arch 的 `dbus` 已随 `systemd` / `base` 装好，用户会话总线由 systemd 自动启动，XFCE 不需要额外的 `dbus-x11`。直接把它从命令里去掉，不要试图“补装”。

### 坑 3：`startx` 报 `/usr/bin/X: No such file or directory`

现象：

```
/etc/X11/xinit/xserverrc: line 2: /usr/bin/X: No such file or directory
xinit: giving up
xinit: unable to connect to X server: Connection refused
xinit: server error
```

根因：`/usr/bin/X` 由 **`xorg-server`** 包提供。之前那条长命令因坑 1 整体回滚，`xorg-server` 根本没装进去，所以 `xinit` 找不到 X server。修复：`pacman -S xorg-server xorg-xinit`（只装 `xorg` 组在精简环境里容易漏，显式装 `xorg-server` 最稳妥）。

### 坑 4：`noto-fonts-cjk` 撑爆 Live 的 tmpfs

现象：pacman 打印磁盘空间检查后中止。`noto-fonts-cjk` 下载约 188 MiB、解压后约 **298 MiB**，Live 的 tmpfs 若只有几百 MB 就装不下。两个解法：

1. 用轻量的 `wqy-zenhei`（十几 MB），中文字形够用（推荐）；
2. 把 VBox 内存调到 4 GB 以上再装 Noto。

### 坑 5：tty 上的“豆腐块”不是缺字体，是 locale

现象：`pacman -Syu` 的输出里每个汉字是方框。原因是构建时默认 `LANG=zh_CN.UTF-8`，程序输出中文，而 Linux 文字终端（tty1）的控制台字体不含中文字形。装 `noto-fonts-cjk` 只管图形界面，**修不了 tty 控制台**。

- 当前会话临时规避：`export LANG=C.UTF-8`，之后输出为英文。
- 长期规避：`make customize` 里语言默认已是 `en_US.UTF-8`（英文），重建 ISO 后 tty 不再有豆腐块。需要中文界面时在 customize 里勾选 `zh_CN.UTF-8`。

### 坑 6：Live 会话里装的包重启后丢失

这是 Live ISO 的固有行为，不是 bug。想让桌面和字体长期存在，只能固化进 ISO（第 6 节）。

## 5. 命令踩坑速查表

| 现象 | 根因 | 处理 |
| --- | --- | --- |
| `target not found: dbus-x11` | Arch 无此包（Debian/Ubuntu 包名） | 删除该项 |
| 一条命令里一个错名导致全没装 | pacman 交易整体回滚 | 修正所有包名后重跑 |
| `/usr/bin/X: No such file or directory` | 缺 `xorg-server` | `pacman -S xorg-server xorg-xinit` |
| pacman 空间检查后中止 | tmpfs 太小 | 换 `wqy-zenhei` 或加内存 |
| tty 中文方框 | 控制台字体无中文字形 | `export LANG=C.UTF-8` 或默认英文 locale |
| `sudo: not found` | 已是 root，Arch 基础 ISO 无 sudo | 直接执行命令 |
| 重启后桌面/字体消失 | Live 会话特性 | 固化进 ISO |

## 6. 固化进 ISO（可选）

在 `profiles/archlinux/packages.x86_64`（Manjaro 则用对应 profile 的包清单）里加入：

```
xorg-server
xorg-xinit
xfce4
wqy-zenhei
fontconfig
```

需要完整 Noto 字体再追加 `noto-fonts noto-fonts-cjk noto-fonts-emoji ttf-dejavu`。然后执行 `make`（或 `make chroot` → `make iso`）重建，新 ISO 开机即带桌面。

注意体积：XFCE + X server 会让 ISO 明显变大；若追求精简，优先 `wqy-zenhei` 而非 Noto CJK。语言默认由 `make customize` 的选择决定（默认英文）。

## 7. 验证清单

- [ ] `ping -c 3 archlinux.org` 通
- [ ] `df -h /` 余量足够
- [ ] `pacman -S xorg-server xorg-xinit xfce4 wqy-zenhei fontconfig` 无 `target not found`
- [ ] `ls -l /usr/bin/X` 存在
- [ ] `echo 'exec startxfce4' > ~/.xinitrc` 后 `startx` 进入桌面
- [ ] 桌面里中文正常显示
