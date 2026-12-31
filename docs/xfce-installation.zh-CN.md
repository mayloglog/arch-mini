# 在 arch-mini Live ISO 中安装 XFCE 与中文字体

> 适用对象：在 VirtualBox / QEMU 中启动 arch-mini 基础 ISO 后，想临时获得图形桌面与中文显示的用户；以及需要把桌面固化进 ISO 的定制者。
> 本文记录的都是实际踩过的坑，命令均在当前 ISO（root 密码 `root`、systemd-networkd 自动配网）中验证过思路。

## 1. 先理清两种目标

| 目标 | 做法 | 重启后 |
| --- | --- | --- |
| 临时在 Live 里看桌面 | 在 Live shell 里 `pacman -S` 安装，本文第 3 节 | 丢失，属正常现象 |
| 让 ISO 开机自带桌面 | 把包加进 `profiles/<distro>/packages.<arch>` 后重建，本文第 6 节 | 固化在 squashfs 中 |

基础 ISO 是纯 tty 系统：包清单里**没有** X server、XFCE、显示管理器或中文字体，所以必须自己装。

## 2. 前置条件

- **root 登录**：ISO 的 `root` 密码默认为 **`root`**（`mods/02-ssh-mod` 构建时设置，也用于 SSH 登录），登录后就是 root。基础 ISO 没有 `sudo`，命令前不要加。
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

- **磁盘余量**：Live 根分区的 overlay 可写层是 **tmpfs（内存盘）**，archiso 默认把它的上限写死为 **`cow_spacesize=256M`**——与虚拟机给了多少内存无关（即使宿主可见内存较大，例如假设为 24 GB，可写层仍是 256M）。装大包前先看：

  ```
  df -h /run/archiso/cowspace
  ```

  可用只有约 109M 时，`xfce4` + 字体（解压后数百 MB）必然撑爆。解决办法见坑 4（启动时加内核参数 `cow_spacesize=4G`）或第 3 节的轻量字体方案。

### 假如你拉取的源是 manjaro

上面"以 root 登录、无需 sudo"是按本仓库 ISO 的默认行为写的。如果你的 ISO 是用 `TARGET_DISTRO=manjaro` 构建的（走 `profiles/manjaro/` 的仓库），有几处差异要注意：

**1. 用户/权限模型**：本项目的 ISO 无论 arch 还是 manjaro profile，构建时都由 `mods/02-ssh-mod` 把 root 密码设为 `root`、SSH 允许 root 密码登录，所以两个 profile 都能直接用 `root`/`root` 登录并以 root 执行（不涉及 sudo）。但上游 Manjaro 发行版的习惯是"密码普通用户 + `sudo`"、并没有空密码 root；若你用的是官方 Manjaro 装出的系统而非本仓库 ISO，本文命令要加 `sudo`（或先 `su -` 切 root）。第 7 节给新建用户设空密码时，仍要确认 PAM 已开 `nullok`，否则空密码登录被拒。

**2. 换源用 pacman-mirrors，别用 reflector**：Manjaro 镜像带的是自己的分支仓库，绝对不能套用 Arch 的 mirrorlist 或 reflector（会把库替换成 Arch 版、依赖断裂）。改源用：

```
sudo pacman-mirrors -f 5 && sudo pacman -Syu
```

**3. 双 keyring**：签名要同时载入 Arch 和 Manjaro 两套，遇 `签名无效 / NO_PUBKEY` 时执行：

```
sudo pacman-key --init
sudo pacman-key --populate archlinux manjaro
```

**4. 内核与显卡驱动走 mhwd**：内核是版本化命名（`linux66`、`linux612` 等），不要写 `pacman -S linux`；显卡驱动用 `sudo mhwd -a pci nonfree 0300`，不要手装 `nvidia`。查内核用 `mhwd-kernel -li`。

**5. 桌面包名基本一致**：`pacman -S xfce4 xfce4-goodies` 照用；Manjaro 额外有 `manjaro-xfce-settings`（官方主题，和别的 `manjaro-*-settings` 互斥，只能装一个），可选装以贴近官方 ISO 外观。

**6. multilib 默认开启**：Manjaro 的 `[multilib]` 不用像 Arch 那样手动取消注释；仓库里 `community` 已并入 `extra`，见到 `.pacnew` 用 `pacdiff` 合并即可。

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

### 坑 4：CoW 可写层只有 256M，装 XFCE / 大字体时空间不足

现象：`df -h /` 显示根分区只有 256M、可用约 109M， pacman 打印磁盘空间检查后中止；`xfce4` + 字体解压后数百 MB（其中 `noto-fonts-cjk` 单项约 298 MiB），必然装不下。**这不是物理内存不够**——即使给 VBox 分配较大内存（例如假设为 24 GB），可写层仍是 256M。

根因：archiso 的 overlay 可写层挂载在 `/run/archiso/cowspace`，大小由内核参数 `cow_spacesize=` 控制，**官方默认值写死为 `256M`**，与物理内存无关（mkinitcpio-archiso 的 `hooks/archiso`：`cow_spacesize="$(getarg 'cow_spacesize' '256M')"`）。

官方推荐：**ArchWiki「archiso → Adjust the size of the CoW filesystem」明确建议内存充足的系统设为 `cow_spacesize=4G`**。本项目已按推荐值把 `cow_spacesize=4G` 作为默认 `KERNEL_PARAMS` 注入所有 grub/syslinux 菜单（见 `args.sh`，可用环境变量覆盖）。

三种解法：

1. **构建时永久解决（本项目已采用）**：`args.sh` 的 `KERNEL_PARAMS` 默认为 `cow_spacesize=4G`，由 `render_bootloader()` 替换模板的 `%KERNEL_PARAMS%`，BIOS/EFI 全部生效；重建 ISO 后开箱即有 4G 可写层。
2. **启动时临时解决（不重建 ISO）**：GRUB 菜单按 `e`，在内核行加 `cow_spacesize=2G`（或 4G），`Ctrl+X` 启动；进去后 `df -h /run/archiso/cowspace` 确认变大。
3. **进入系统后原地扩容**：`mount -o remount,size=4G /run/archiso/cowspace`（ArchWiki 给出的命令；前提是该 tmpfs 还有可分配内存）。

若仍想省空间，用轻量的 `wqy-zenhei`（十几 MB）替代 `noto-fonts-cjk`。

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
| pacman 空间检查后中止 / 根分区只有 256M | `cow_spacesize` 默认 256M，非物理内存不足 | 内核参数 `cow_spacesize=4G` 或换 `wqy-zenhei` |
| tty 中文方框 | 控制台字体无中文字形 | `export LANG=C.UTF-8` 或默认英文 locale |
| `sudo: not found` | 已是 root，Arch 基础 ISO 无 sudo | 直接执行命令 |
| 重启后桌面/字体消失 | Live 会话特性 | 固化进 ISO |

## 6. 在已装好的磁盘系统里切换为中文

前面几节针对 Live ISO（临时会话，重启丢失）。如果是用 `test/install-iso-to-disk.sh` 把系统装到磁盘后想让界面和程序输出中文，按下面做——结果持久保存，重启不丢。

> 前提：已能启动进磁盘系统、联网正常；以 root 执行（普通用户给命令加 `sudo`，包清单里含 `sudo`）。

### 6.1 启用中文 locale

Arch 的中文 locale 由 `glibc` 自带，**没有** Fedora 的 `langpacks-zh_CN` 可装，也不用装什么"语言包"——只要打开并生成：

```
sed -i 's/^#zh_CN.UTF-8 UTF-8/zh_CN.UTF-8 UTF-8/' /etc/locale.gen
locale-gen
echo 'LANG=zh_CN.UTF-8' > /etc/locale.conf
```

重新登录（或重启）生效，之后 pacman、命令行程序的输出变成中文。

### 6.2 装中文字体（图形界面）

中文 locale 只负责"程序输出中文"，**界面 / 网页里的汉字能否显示取决于字体**。轻量方案：

```
pacman -S wqy-zenhei fontconfig
fc-cache -fv
```

完整方案（体积大）：`pacman -S noto-fonts noto-fonts-cjk noto-fonts-emoji ttf-dejavu`。

### 6.3 注意：tty 控制台的方框修不了

Linux 文字终端（tty1）的控制台字体不含中文字形，装 `noto-fonts-cjk` 也只管图形界面。想让 tty 输出英文，临时 `export LANG=C.UTF-8`；想把系统整体改回英文，把 `/etc/locale.conf` 的 `LANG` 改回 `en_US.UTF-8`（图形界面只要字体还在，仍可显示中文）。这与坑 5 是同一回事。

### 6.4 验证

```
locale                  # LANG=zh_CN.UTF-8
locale -a | grep zh_CN  # 有 zh_CN.utf8
fc-list :lang=zh        # 有中文字体输出
```

重新登录后 pacman 输出中文、图形界面中文正常显示即可。

## 7. 开机直接进 XFCE 桌面（已装好的磁盘系统）

用显示管理器（LightDM）启动桌面，开机后进入图形登录界面，登录后即 XFCE：

```
pacman -S lightdm lightdm-gtk-greeter
systemctl enable lightdm.service
systemctl set-default graphical.target
```

图形登录后需要一个普通用户（不建议直接用 root 登录 greeter）。新建用户并设密码（把 `<用户名>` 换成你想要的用户名）：

```
useradd -m <用户名>
passwd <用户名>
```

**`passwd` 后面跟的是用户名，不是密码**：想给 `<用户名>` 设密码必须写 `passwd <用户名>`，然后按提示输入两次密码（屏幕不回显字符，属正常）。如果误写成纯数字（如 `passwd 123`），`passwd` 会把它当用户名，报 `passwd: Provided user name is not a valid name`（用户名也不能是纯数字）；正确做法是 `passwd <用户名>` 后在两个提示里都输入你要设置的密码。可用 `id <用户名>` 确认用户已建好。

新建用户默认**不能 sudo**：Arch 的 `/etc/sudoers` 里 `%wheel` 那行是注释掉的，只 `useradd` 会出现 `<用户名> 未出现在 sudoers 文件中`。以 root 执行下面三条无引号短命令，然后**退出重新登录**让组信息生效：

```
usermod -aG wheel <用户名>
sed -i /^#.*wheel/s/^#// /etc/sudoers
visudo -c
```

`visudo -c` 显示 OK 后，`sudo pacman -Syu` 即可用。若暂时不想配置 sudo，直接 `su -` 切到 root 操作也行。

- 适用对象是**已装到磁盘的系统**（如 `test/install-iso-to-disk.sh` 装出来的 VDI）；在 Live ISO 里执行重启后会丢失，属正常现象。
- 这套是标准做法，有登录界面、支持多用户切换；`set-default graphical.target` 必须执行，否则开机仍停在 tty。
- 需要免密自动登录时，再编辑 `/etc/lightdm/lightdm.conf` 的 `[Seat:*]` 段加 `autologin-user=<用户名>` 与 `autologin-user-timeout=0`。

### 7.1 LightDM 报 `enabled` 却起不来（精简 rootfs 必踩）

> **新 ISO 已内置修复**：`mods/01-base-mod/install.sh` 在构建 rootfs 时幂等预建 lightdm 用户和下面三个目录，因此从新 ISO 装出的系统，无论 lightdm 是构建时装还是你在 `make chroot` 里手动 `pacman -S lightdm` 装，都不会再踩这个坑。本节下面的命令是给**旧 ISO 装出、或已经在手动 chroot 阶段踩了坑的系统**补救用的。

现象：`systemctl enable lightdm.service` 成功、`graphical.target` 也设了，但开机只到 tty，`systemctl status lightdm` 显示 `status=1/FAILURE`，systemd 重试 5 次后 `start-limit-hit`。

根因分层（按排查顺序，都是同一件事的不同表现）：

1. **三个运行时目录不存在（真正的根因）**：`pacstrap` 构建 rootfs 时**不执行 systemd 的 tmpfiles.d**，而 Arch 的 `lightdm` 包正是靠 `/usr/lib/tmpfiles.d/lightdm.conf` 在开机时创建以下三个目录。缺任意一个都会让 greeter 启动失败：

   ```bash
   install -d -o lightdm -g lightdm -m 0700 /var/lib/lightdm        # lightdm 用户的 HOME，缺它报 Error writing X authority: /var/lib/lightdm/.Xauthority: No such file or directory
   install -d -o lightdm -g lightdm -m 0755 /var/lib/lightdm-data    # 用户数据目录，缺它报 Could not create/enumerate user data directory
   install -d -o lightdm -g lightdm -m 0755 /var/cache/lightdm       # 缓存目录
   ```

   其中 `/var/lib/lightdm`（HOME）最容易漏——只看 `journalctl -u lightdm.service` 是看不出这个原因的，因为 greeter 真正的报错在 `/var/log/lightdm/seat0-greeter.log`。建完执行 `systemctl reset-failed lightdm.service && systemctl restart lightdm.service`。

2. **`NoSuchSession: No session 'cN' known` 是连带噪音**：greeter 因上面的原因秒退，会话还没注册进 logind 就没了，不用去改 PAM 或 logind。`system-login` 里已有 `-session optional pam_systemd.so`（Arch 默认），不需要往 `/etc/pam.d/lightdm` 追加。

3. **确认 greeter 真正原因的正确姿势**（`journalctl -u` 只看得到主进程）：

   ```bash
   tail -20 /var/log/lightdm/seat0-greeter.log
   systemctl stop lightdm.service
   timeout 10 lightdm --debug          # 前台调试，直接打印 greeter 失败点
   ```

成功标志：`systemctl is-active lightdm.service` 稳定为 `active`，greeter 日志出现 `Starting lightdm-gtk-greeter`，按 `Alt+F1` 回到 tty1 可见登录界面。`Gtk-WARNING: Drawing a gadget with negative dimensions` 是无害的界面警告，可忽略。

## 8. 固化进 ISO（可选）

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

## 9. 验证清单

- [ ] `ping -c 3 archlinux.org` 通
- [ ] `df -h /` 余量足够
- [ ] `pacman -S xorg-server xorg-xinit xfce4 wqy-zenhei fontconfig` 无 `target not found`
- [ ] `ls -l /usr/bin/X` 存在
- [ ] `echo 'exec startxfce4' > ~/.xinitrc` 后 `startx` 进入桌面
- [ ] 桌面里中文正常显示

## 快速安装命令合集（整段复制，一次回车）

如果你已确认网络可用、且是在 **chroot 内**（`make chroot` 进去后，或 `arch-chroot` 进磁盘系统），把下面**整个代码块**全选复制、粘贴到提示符后按一次回车即可。它依次完成：装包 → 切 NetworkManager → 建开机自动创建的 liveuser → 配 LightDM 自动登录 → 启用图形启动。所有步骤幂等，重跑安全。

- 代码块用 `bash <<'EOF'` 包住：粘贴后 bash 会一次性执行里面全部命令，中途无需再按键。
- **复制粘贴不经过输入法**，代码里的引号、`[Seat:*]` / `[Autologin]` / `[daemon]` 里的 `*` 等不会被转成全角，放心整段贴；若习惯在 VBox 控制台逐字手敲，则改用正文的无引号短命令。
- 核心包装不上会**立即停**（`set -e`），方便定位。
- 这套是 LightDM + liveuser 自动登录，比正文第 7 节的手动建用户更适合 Live ISO；XFCE 会话名以本机 `ls /usr/share/xsessions/` 为准（可能是 `xfce.desktop`）。

```
bash <<'EOF'
set -e

# 1) 核心包（Arch 与 Manjaro 通用；Manjaro 请先在普通系统里 sudo pacman -Syu）
pacman -S --noconfirm xorg-server xorg-xinit
pacman -S --noconfirm xfce4
pacman -S --noconfirm lightdm lightdm-gtk-greeter
pacman -S --noconfirm networkmanager network-manager-applet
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
Before=lightdm.service
[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/bin/create-liveuser
[Install]
WantedBy=multi-user.target
SV

# 4) LightDM 自动登录 + 图形启动
mkdir -p /etc/lightdm/lightdm.conf.d
cat > /etc/lightdm/lightdm.conf.d/99-autologin.conf <<'LD'
[Seat:*]
autologin-user=liveuser
autologin-user-timeout=0
LD
systemctl daemon-reload
systemctl enable create-liveuser.service
systemctl enable lightdm.service
systemctl set-default graphical.target

# 5) 验证
ls /usr/share/xsessions/
systemctl is-active lightdm.service
echo "=== Desktop ready. Type 'exit', then run 'make iso' (or reboot). ==="
EOF
```

若粘贴后报 `$'\r': command not found` 或 `set: -\r 无效选项`，说明剪贴板带进了 Windows 的 CRLF 行尾：把命令逐行手敲（用正文短命令），或先执行 `printf %s "$(cat)" | sed 's/\r$//'` 处理后重试。这是 Windows 复制到 Linux 终端的通用坑，与脚本无关。

若你的 ISO 是**从 SSH 连进去的磁盘系统**而非 chroot，且已按装盘流程锁定 root、改用普通用户，就把每处 `pacman -S` 和 `systemctl` 前加 `sudo`；本仓库 ISO 的 Live 环境默认 root 密码为 `root`，直接用 root 即可，不用加。
