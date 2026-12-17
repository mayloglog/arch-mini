# 在 arch-mini 中安装 Cinnamon（肉桂）桌面并以 liveuser 自动登录

> 目标效果对齐 Arch 官方 Live CD：开机 → LightDM 自动以 `liveuser` 登录 → 直接进入 Cinnamon 桌面，无需输入密码。
> 本文命令均在 arch-mini 基础 ISO 装出的系统上验证过思路；从 SSH 连接时可整段粘贴，在 VBox 控制台逐字输入时优先用文中的无引号短命令。

## 1. 先选目标

| 目标                | 做法                                        | 重启后          |
| ----------------- | ----------------------------------------- | ------------ |
| 临时在 Live ISO 里看桌面 | 第 3～6 节直接装，但**不**执行 `systemctl enable` 也行 | 丢失，属正常现象     |
| 磁盘系统开机自动进桌面       | 完整走第 3～7 节                                | 持久保存         |
| 把桌面固化进 ISO        | 第 9 节，重建 ISO                              | 新 ISO 开机即带桌面 |

基础 ISO 是纯 tty 系统：包清单里**没有** X server、桌面、显示管理器或中文字体，必须自己装。

## 2. 前置条件

- **以 root 执行**：ISO 的 `root` 密码默认为 **`root`**（`mods/02-ssh-mod` 在构建时设置，也用于 SSH 登录），登录后就是 root；基础 ISO 没有 `sudo`，命令前不要加。若用普通用户，在每条命令前加 `sudo`。

- **网络**：基础 ISO 由 `systemd-networkd` + `/etc/systemd/network/20-wired.network`（`DHCP=yes`）自动配网。先验证装桌面前能联网：
  
  ```
  ping -c 3 archlinux.org
  ```
  
  不通时按 [xfce-installation.zh-CN.md](xfce-installation.zh-CN.md) 第 2 节的静态 IP 兜底方法处理。**装了 Cinnamon 之后必须切到 NetworkManager**，否则网络设置面板会报"需要运行 NetworkManager"，做法见第 3 节与坑 7。

- **磁盘余量**：Live 会话的可写层是 tmpfs，本项目已把 `cow_spacesize=4G` 设为默认内核参数；临时安装前仍建议确认：
  
  ```
  df -h /run/archiso/cowspace
  ```
  
  Cinnamon 比 XFCE 大，若可用空间低于 1G，按 [xfce-installation.zh-CN.md](xfce-installation.zh-CN.md) 坑 4 的三种方法扩容。**装到磁盘的系统不受此限制。**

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

**4. 内核与显卡驱动走 mhwd**：内核是版本化命名（`linux66`、`linux612` 等），不要写 `pacman -S linux`；显卡驱动用 `sudo mhwd -a pci nonfree 0300`，不要手装 `nvidia`。查内核用 `mhwd-kernel -li`。

**5. 桌面包名基本一致**：`pacman -S cinnamon lightdm lightdm-gtk-greeter` 照用；Manjaro 额外有 `manjaro-cinnamon-settings`（官方主题，和别的 `manjaro-*-settings` 互斥，只能装一个），可选装以贴近官方外观。

**6. multilib 默认开启**：Manjaro 的 `[multilib]` 不用像 Arch 那样手动取消注释；仓库里 `community` 已并入 `extra`，见到 `.pacnew` 用 `pacdiff` 合并即可。

## 3. 安装 Cinnamon 与 LightDM

**分四条装**。这是从 XFCE 踩坑里学到的：`pacman -S a b c` 只要有一个包名写错，整笔交易回滚、一个包都装不上，分条装便于定位失败点。

```
pacman -S --noconfirm xorg-server
pacman -S --noconfirm cinnamon
pacman -S --noconfirm lightdm lightdm-gtk-greeter
pacman -S --noconfirm wqy-zenhei fontconfig
fc-cache -fv
```

建议补装的常用组件（托盘网络、终端、磁盘工具）：

```
pacman -S --noconfirm networkmanager network-manager-applet
pacman -S --noconfirm velocitty baobab gnome-disk-utility
```

- `velocitty`：轻量终端模拟器（包名就是 `velocitty`，Arch `extra` 里有，不是 `velociraptor`）。
- `baobab`：图形化磁盘占用分析（谁占了空间）。
- `gnome-disk-utility`：磁盘管理（分区、挂载、SMART）。

> 精简取舍：原方案里的 `network-manager-applet` 提供托盘网络图标，但若网络面板仍报错可去掉；`gnome-terminal` 被更轻的 `velocitty` 取代。

**装桌面后切换网络管理（关键，见坑 7）**：`networkmanager` 包虽已装，但基础 ISO 默认只 enable 了 `systemd-networkd`，`NetworkManager.service` 是 disabled，Cinnamon 网络面板会因查不到 NetworkManager 而报错。两者同时管同一网卡还会冲突，所以切过去：

```
systemctl enable NetworkManager.service
systemctl disable systemd-networkd.service
rm -f /etc/systemd/network/20-wired.network
```

完成后确认 Cinnamon 的 session 文件存在——LightDM 靠它识别桌面：

```
ls /usr/share/xsessions/
```

应看到 `cinnamon.desktop`（软件渲染会话是 `cinnamon2d.desktop`，显卡异常时在登录界面选它）。

## 4. 让 liveuser 在开机时自动创建

官方 Live CD 的桌面用户叫 `liveuser`，但**这个用户并不是固化在 ISO 里的**——`archiso` 官方仓库的 releng profile 的 `airootfs/etc/passwd` 里只有 `root`，liveuser 是开机时由初始化逻辑按模板创建的。这样做有两个好处：每次启动都是全新的干净家目录；把这套 rootfs 装到磁盘后，不会残留一个空密码、免密 sudo 的 liveuser。

本项目用同样思路：不手动 `useradd`，而是放一个幂等的创建脚本，交给 systemd 在图形登录之前跑一次。

**第 1 步：写创建脚本**（`id liveuser` 已存在就直接退出，保证幂等）：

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

脚本做了四件事：建用户、设空密码、加入常用组（音频/视频/网络/存储）、写免密 sudo 的 drop-in。想关掉免密 sudo，删掉脚本里 `echo ... sudoers.d` 和 `chmod 440` 两行即可。

**第 2 步：写 oneshot service**，用 `Before=lightdm.service` 保证在显示管理器启动前建好用户：

```
cat > /etc/systemd/system/create-liveuser.service <<'EOF'
[Unit]
Description=Create liveuser for Live desktop autologin
Before=lightdm.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/bin/create-liveuser

[Install]
WantedBy=multi-user.target
EOF
```

**第 3 步：启用并立即验证**（不必等重启）：

```
systemctl daemon-reload
systemctl enable create-liveuser.service
systemctl start create-liveuser.service
id liveuser
passwd -S liveuser
```

`id liveuser` 有输出、`passwd -S` 显示空密码状态（第二个字段为 `NP` 或密码为空），说明脚本生效。重启后由 service 在开机阶段自动重建，不用手工干预。

**空密码登录需要 PAM 允许**：新 ISO 的 `mods/01-base-mod/install.sh` 已对 `/etc/pam.d/system-auth` 和 `/etc/pam.d/login` 的 `pam_unix.so` 加了 `nullok`，无需再动。旧 ISO 装出的系统若自动登录失败，用这条补：

```
grep -q nullok /etc/pam.d/system-auth || sed -i /pam_unix.so/s/$/\ nullok/ /etc/pam.d/system-auth
```

注意 `nullok` 前的空格用反斜杠 `\ ` 转义（`s/$/\ nullok/`），这样命令里没有引号、不受中文输入法影响；若写成裸空格 `sed -i /pam_unix.so/s/$/ nullok/ ...`，shell 会把 ` nullok/` 拆成另一个参数，报 `sed: unterminated s command`。

> **与旧做法的区别**：以前是在这里直接 `useradd` 把 liveuser 固化进 rootfs，那样 `make iso` 后 ISO 里、以及用 `test/install-iso-to-disk.sh` 装出的磁盘系统里都会留下这个用户。现在改成开机由 service 创建，磁盘系统是否保留 liveuser 全看你有没有 `systemctl enable create-liveuser.service`——不需要时在磁盘系统里 `systemctl disable --now create-liveuser.service` 即可，不会像固化方案那样删不干净。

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
systemctl status create-liveuser.service
cat /etc/lightdm/lightdm.conf.d/99-autologin.conf
systemctl status lightdm.service
```

- `id liveuser` 无输出 → 开机创建没跑。查 `systemctl status create-liveuser.service`：未 enable 就按第 4 节第 3 步启用；`failed` 就看 `journalctl -u create-liveuser.service`（常见是脚本没执行位）。
- 用户有、但 lightdm 比创建脚本先跑 → 确认 service 里有 `Before=lightdm.service`，然后 `systemctl daemon-reload`。
- drop-in 文件不存在或拼写错误 → 重写第 5 节。注意 `[Seat:*]` 的星号不能被输入法转成全角字符。
- lightdm 服务未 active → 回到坑 1。
- 仍失败且日志提示认证被拒 → 检查 `/etc/pam.d/lightdm-autologin` 是否被改过；Arch 默认有 `auth required pam_permit.so`。

### 坑 4：空密码用户能自动登录，但锁屏后解不开

锁屏解锁走 `system-auth`，需要 `pam_unix.so` 带 `nullok`。按第 4 节的那条 `grep -q nullok ... || sed -i ...` 补上，然后重新登录。

### 坑 5：Live 会话里装的桌面重启后消失

这是 Live ISO 的固有行为，不是 bug。要长期存在，用 `test/install-iso-to-disk.sh` 装到磁盘（第 3～7 节在磁盘系统里执行），或按第 9 节固化进 ISO。

### 坑 6：tty 上的中文是豆腐块

Linux 文字终端字体不含中文字形，装 `wqy-zenhei` 只管图形界面，修不了 tty。临时规避 `export LANG=C.UTF-8`；长期把 `make customize` 的语言选为英文。图形界面中文不受影响。

### 坑 7：网络设置面板提示"需要运行 NetworkManager"

Cinnamon/GNOME 的网络设置面板通过 D-Bus 向 NetworkManager 查询网络设备；`NetworkManager.service` 没运行时就弹这个提示（托盘也可能没有网络图标）。

**根因**：`networkmanager` 和 `network-manager-applet` 包都在，但基础 ISO 的语法是 `systemd-networkd` enabled、`NetworkManager.service` disabled。光装包不够，服务没起来面板就拿不到信息。

**修复**（即第 3 节的切换）：

```
systemctl enable NetworkManager.service
systemctl disable systemd-networkd.service
rm -f /etc/systemd/network/20-wired.network
```

删掉 `20-wired.network` 是为了避免两个守护进程同时配同一网卡导致冲突，DHCP 交给 NetworkManager。验证：

```
systemctl is-enabled NetworkManager.service
systemctl is-enabled systemd-networkd.service
```

应分别是 `enabled` 和 `disabled`。`test/install-cinnamon.sh` 已内置这段切换，重跑脚本即可幂等修复。若切完仍无网络图标，进桌面后查 `nmcli device status` 确认网卡拿到连接。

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
velocitty
baobab
gnome-disk-utility
```

若要做中文界面，把 `LANG=zh_CN.UTF-8` 写入 `airootfs/etc/locale.conf` 并在 `locale.gen` 启用 `zh_CN.UTF-8`；见 `test/install-cinnamon.sh --zh-CN` 的实现。同样别忘了 NetworkManager 切换：在 chroot 内 enable `NetworkManager.service`、disable `systemd-networkd.service` 并删掉 `/etc/systemd/network/20-wired.network`（第 3 节/坑 7）。

然后重建。要让新 ISO 开机就自动以 liveuser 登录，还需要把第 4、5 节的**创建脚本、service 和 drop-in 配置**固化——包清单只装包，不会建用户、不会写这些文件：

1. 执行 `make chroot` 进入 chroot；
2. 在 chroot 内按第 4 节第 1、2 步写入 `/usr/local/bin/create-liveuser` 和 `/etc/systemd/system/create-liveuser.service`，并执行第 3 步的 `systemctl daemon-reload` + `systemctl enable create-liveuser.service`（chroot 里 `systemctl enable` 会写 `multi-user.target.wants` 软链，不会被 `make iso` 清掉）；再按第 5 节写 lightdm drop-in；
3. `id liveuser` 此时应无输出——**这是对的**：用户留给开机时由 service 创建，ISO 里不固化；
4. `exit` 退出 chroot，再执行 `make iso` 重新打包。

`mods/01-base-mod` 已经预建 lightdm 用户和 PAM `nullok`，所以第 4 节里 PAM 那部分不用在 chroot 中重复执行。要点：固化进 ISO 的是**脚本 + service + drop-in**三份配置，不是 liveuser 用户本身；这样用它装出的磁盘系统也不会自带 liveuser，是否创建由 service 的 enable 状态决定。

注意体积：Cinnamon + X server + 字体让 ISO 明显变大；追求精简可去掉 `network-manager-applet`、`gnome-disk-utility`、`baobab`，终端保留轻量的 `velocitty`，中文字体保留 `wqy-zenhei`。

## 可选组件（对齐 Linux Mint Cinnamon 的常用程序）

Linux Mint Cinnamon 版预装了一批应用，本基础 ISO 里一样都没有。下面按"`命令` #程序名，用途"列出，按需挑选、逐条安装；整段复制也行，某个包不在源里只会报 `target not found`，不影响已装好的。基础 ISO 没有 `sudo`，直接以 root 执行；普通用户每条前加 `sudo`。

> `cinnamon` 包已自带设置中心（System Settings）、`nemo` 文件管理器、`muffin` 窗口管理器、`cinnamon-screenshot` 截图、`cinnamon-menu-editor` 菜单编辑器等，下面不再重复。参考目录里的 `mate-*` / `metacity` 是 MATE 桌面的组件，与 Cinnamon 无关，无需安装。

### A. Mint 自家 X-Apps（Arch / Manjaro 官方仓库可直接装）

```
pacman -S xed          # Xed 文本编辑器，编辑文本用
pacman -S xreader      # Xreader 文档查看器，看 PDF / PS / EPUB 用
pacman -S xviewer      # Xviewer 图片查看器，浏览和旋转图片用
pacman -S velocitty    # Velocitty 终端，命令行用（第 3 节已装）
pacman -S unfold       # Unfold 归档管理器，解压和压缩用
pacman -S thingy       # Thingy 最近文档，快速打开常用文件用
pacman -S sticky       # Sticky 便签，在桌面记便签用
pacman -S superlight   # Superlight 系统监视器，查看资源和进程用
```

### B. Mint 里预装、Arch 官方仓库也有的通用应用

```
pacman -S blueman               # 蓝牙管理器，连接蓝牙设备用
pacman -S gparted               # GParted 分区编辑器，创建和调整分区用
pacman -S gnome-disk-utility    # 磁盘工具，格式化、挂载、看 SMART 用（第 3 节已装）
pacman -S baobab                # 磁盘占用分析，查看文件夹大小用（第 3 节已装）
pacman -S gnome-system-monitor  # 系统监视器，查看进程和资源用
pacman -S gnome-calculator      # 计算器，算术和科学计算用
pacman -S gnome-calendar        # 日历，管理日程用
pacman -S simple-scan           # 文档扫描，连接扫描仪用
pacman -S file-roller           # 归档管理器，解压压缩包用（与 unfold 二选一）
pacman -S gnome-font-viewer     # 字体查看器，预览系统字体用
pacman -S remmina               # 远程桌面客户端，RDP / VNC 连接用
pacman -S gufw                  # 防火墙配置，管理 ufw 规则用
pacman -S gucharmap             # 字符映射表，输入特殊符号用
pacman -S seahorse              # 密码和密钥管理，管理 GPG 密钥用
pacman -S timeshift             # 系统快照与还原，备份系统用（替代 mintbackup）
pacman -S orca                  # 屏幕阅读器，无障碍朗读用
pacman -S onboard               # 屏幕软键盘，触摸屏输入用
pacman -S system-config-printer # 打印机配置，设置 CUPS 打印机用
pacman -S xterm                 # XTerm 终端，最简终端用
pacman -S gnome-online-accounts # 在线账户，接入云账号用
pacman -S texinfo               # info 文档查看器，读 TexInfo 手册用
pacman -S xdg-user-dirs-gtk     # 用户目录本地化，把「桌面/下载」等目录名翻成中文用
pacman -S fcitx5 fcitx5-chinese-addons fcitx5-configtool # Fcitx5 中文输入法及配置，输入中文用
```

### C. Mint 独有程序 → Arch / Manjaro 替代版

`mint*` 系列只在 Linux Mint 自己的仓库里，Arch 官方仓库没有同名包。对照如下（"命令"列可直接执行）：

| Mint 程序                   | 用途                   | Arch / Manjaro 替代命令                                                       |
| ------------------------- | -------------------- | ------------------------------------------------------------------------- |
| mintinstall               | 软件管理器                | `pacman -S` 命令行；图形前端装 AUR `pamac`（Manjaro 自带 pamac）                       |
| mintupdate                | 更新管理器                | `pacman -Syu`                                                             |
| mintsources               | 软件源配置                | 编辑 `/etc/pacman.conf`；Manjaro 用 `pacman-mirrors -f 5`                     |
| mintbackup                | 备份工具                 | `pacman -S timeshift`，或用 `rsync`                                          |
| mintdrivers               | 驱动管理器                | Manjaro 用 `mhwd -l` / `mhwd -a pci free 0300`；Arch 手动装驱动                  |
| mintreport                | 系统报告 / 故障排查          | `pacman -S gnome-system-monitor` + `journalctl -b -p err`                 |
| mintsysadm                | 用户与系统管理              | `useradd` / `passwd` / `usermod`；图形前端用 AUR `gnome-system-tools`           |
| mintlocale                | 语言设置                 | `localectl set-locale LANG=zh_CN.UTF-8` + `locale-gen`                    |
| mintwelcome               | 欢迎界面                 | 无对应，跳过                                                                    |
| captain                   | 安装 `.deb` 包          | `pacman -U <包文件>`（Arch 包是 `.pkg.tar.zst`）                                 |
| debian-installer-launcher | 装系统到磁盘               | 本仓库 `test/install-iso-to-disk.sh` 或 `archinstall`                         |
| boot-repair               | 启动修复                 | AUR `boot-repair`；或手动 `grub-install` + `grub-mkconfig`                    |
| hplj1020                  | HP 1018/1020 加纸后重新激活 | AUR `foo2zjs`                                                             |
| lightdm-settings          | 登录窗口设置               | AUR `lightdm-settings`（依赖 `lightdm-slick-greeter`）                        |
| pix                       | 图片整理与导入              | AUR `pix`；或用官方仓库的 `pacman -S xviewer`                                     |
| mintstick                 | U 盘镜像写入 / 格式化        | `gnome-disk-utility` 的 Disk Image Writer；或 AUR `mintstick` / `ventoy`exit |
| fingwit                   | 指纹配置                 | `pacman -S fprintd`；AUR `fingwit` 在 Arch 上有兼容问题，优先 fprintd                |
| bulky                     | 批量重命名                | AUR `bulky`；或用 `pacman -S thunar` 的批量重命名功能                                |
| drawing                   | 简单画图涂鸦               | `pacman -S drawing`（extra；若源里没有则用 AUR 同名包）                                |

**AUR 包怎么装**：上表标"AUR"的包不在官方仓库。基础 ISO 里先装好编译环境再装一个 AUR 助手，之后 `yay -S <包名>` 即可：

```
pacman -S --noconfirm base-devel git
su - liveuser   # AUR 不能以 root 编译；若还没建 liveuser，先按第 4 节创建
git clone https://aur.archlinux.org/yay-bin.git
cd yay-bin && makepkg -si
```

> Manjaro 的源通常已收录上表多数 AUR 包（含 chaotic-aur），先直接 `pacman -S <包名>` 试，装不上再走 AUR。

## 首次启动设置（Linux Mint OEM 安装的实现方式与自实现）

很多"预装系统"的场景希望：装好系统后**不建真实用户**，交付给最终用户时让对方**第一次开机自己设置用户名、密码、语言和主机名**。Linux Mint 的 "OEM install (for manufacturers)" 就是干这个的。本节先讲清它的实现原理，再给一套在本项目 rootfs 上自己实现的办法（Arch / Manjaro 通用）。

### Mint OEM 是怎么实现的

Mint 的 OEM 安装分三个阶段，靠"一个临时账号 + 一个开机向导 + 一个完成状态"三者配合：

1. **安装阶段（厂商做）**：Ubiquity 以 OEM 模式装系统，只创建一个临时用户 `oem`（自动登录），**不创建最终用户**。装完重启直接进 `oem` 桌面。厂商可在此时装驱动、升级、加软件——但**系统级改动才保留**，`/home/oem` 里的东西不会带给最终用户，想定制新用户家目录要用 `/etc/skel`（Mint 官方发行说明明确写了这点）。
2. **首次启动（最终用户做）**：`oem` 会话每次启动都会自动运行 "Initial Setup" 向导。它其实是 `/usr/bin/oem-config`（一个设置 `GDK_SCALE` 的小 shell wrapper），内部执行 `python3 -tt /usr/lib/live-installer/main.py --oem-config`——即调用安装器 `live-installer` 的 OEM 配置模式。向导收集：语言、键盘布局、真名、登录名、密码、计算机名、是否加密家目录。
3. **收尾**：向导用收集到的信息 `useradd` 建真实用户（UID 1000）、`chpasswd` 设密码、加进各用户组，然后 `userdel` 删掉 `oem` 用户，重启进正常系统。"Inventory 已完成"的状态由系统记住，之后不再弹向导。

要点：**OEM 不是什么特殊内核或安装技术，本质就是"临时用户 + autologin + 一段开机自动运行的配置脚本 + 完成标记"**。所以极简系统完全可以自己搭一套。

### 与本项目的对应关系

| Mint OEM | arch-mini 对应 |
| --- | --- |
| 临时 `oem` 用户 | 开机由 `create-liveuser.service` 创建的 `liveuser`（空密码、wheel/audio/video/network/storage 组） |
| `oem` 会话 autologin | `/etc/lightdm/lightdm.conf.d/99-autologin.conf` 里的 `autologin-user=liveuser`（第 5 节） |
| `/etc/skel` 定制新用户家目录 | 同样机制（家目录每次开机从 `/etc/skel` 复制，见第 4 节） |
| `oem-config` 向导 | 下面自实现的 `/usr/local/sbin/oem-firstboot`（用 `zenity` 弹图形对话框） |
| "向导未完成就每次弹" | 完成标记 `/etc/.oem-firstboot-done`，不存在则运行 |
| PAM 允许空密码登录临时用户 | `mods/01-base-mod` 已给 `system-auth` / `login` 加 `nullok`（第 4 节） |
| 临时用户免密 sudo | `/etc/sudoers.d/liveuser`（第 4 节）；收尾时须一并删除 |

### 前提：只适用于装到磁盘后的持久系统

arch-mini 的 ISO 是只读 squashfs + 内存 overlay（默认 `cow_spacesize=4G`）：在 **Live ISO 里**建的账号、写的标记，**重启全部丢失**。OEM 首次设置针对的是**把系统装到磁盘之后**的第一次启动——那时 `/` 是 ext4/btrfs，改动才持久。下面脚本会先检测 `/` 的文件系统类型，在 Live overlay 会话里直接退出，因此把它固化进 ISO 也不会误触发。

### 实现步骤（在装好的系统里执行，或在 `make chroot` 中固化后打包）

**第 1 步：装向导依赖**（`zenity` 提供图形输入框，Arch/Manjaro 的 `extra` 仓库有；已装 Cinnamon 则 GTK 依赖齐备，两个 profile 的包清单也都含 `sudo`）：

```
pacman -S --noconfirm zenity
```

**第 2 步：写两个脚本**——一个 root 端做实际改动（`oem-apply`），一个在 `liveuser` 会话里弹图形向导并收集信息（`oem-firstboot`）。拆成两段是为了让 root 部分从 stdin 读数据，既避免密码进命令行，又避开 heredoc 套 herestring 的坑。

先写 root 端（保存为 root 所有、仅 root 可读）：

```
cat > /usr/local/sbin/oem-apply <<'APPLY'
#!/bin/bash
# 以 root 运行：从 stdin 依次读 6 行 realname/username/password/hostname/timezone/language
set -e
IFS= read -r realname; IFS= read -r username; IFS= read -r pass1
IFS= read -r hostname; IFS= read -r timezone; IFS= read -r language

id "$username" >/dev/null 2>&1 || useradd -m -c "$realname" -G wheel "$username"

# 密码经 stdin 传给 chpasswd：绝不拼进 shell 字符串，避免特殊字符（引号、句点）出错。
printf '%s:%s\n' "$username" "$pass1" | chpasswd

[ -n "$hostname" ] && hostnamectl set-hostname "$hostname" || true
[ -n "$timezone" ] && timedatectl set-timezone "$timezone" || true
if [ "$language" = "zh" ]; then
    # Arch/Manjaro：先在 locale.gen 放开 zh_CN.UTF-8 再生成（不是 Fedora 的 langpacks-zh_CN）。
    grep -q '^zh_CN.UTF-8' /etc/locale.gen || sed -i 's/^#zh_CN.UTF-8/zh_CN.UTF-8/' /etc/locale.gen
    locale-gen
    printf 'LANG=zh_CN.UTF-8\n' > /etc/locale.conf
fi

# 关掉临时用户：否则下次开机 create-liveuser.service 又会把它建回来。
systemctl disable --now create-liveuser.service >/dev/null 2>&1 || true
rm -f /etc/lightdm/lightdm.conf.d/99-autologin.conf
rm -f /etc/sudoers.d/liveuser
userdel -r liveuser >/dev/null 2>&1 || true

touch /etc/.oem-firstboot-done
/usr/bin/systemctl reboot
APPLY
chmod 0700 /usr/local/sbin/oem-apply
```

再写图形向导（`liveuser` 会话里运行，对话框由它提供显示环境；提权走第 4 节写好的免密 sudo，把收集到的数据用管道喂给 `oem-apply`）：

```
cat > /usr/local/sbin/oem-firstboot <<'SCRIPT'
#!/bin/bash
# 首次启动设置向导：临时 liveuser 会话里自动运行，完成后建真实用户并收尾。
set -e

MARK=/etc/.oem-firstboot-done
[ -e "$MARK" ] && exit 0

# 只在装到磁盘的持久系统上跑；Live ISO 的 RAM overlay 里直接跳过。
root_fs=$(findmnt -no FSTYPE / 2>/dev/null || true)
case "$root_fs" in
    overlay|squashfs|tmpfs) exit 0 ;;
esac

ask() { zenity --entry --title="Initial Setup" --text="$1" 2>/dev/null || true; }

realname=$(ask "Your name (e.g. Zhang San):")
username=$(ask "Username (lowercase letters/digits, e.g. zhangsan):")
[[ "$username" =~ ^[a-z_][a-z0-9_-]*$ ]] || {
    zenity --error --text="Invalid username. Use lowercase letters, digits, - or _." 2>/dev/null || true
    exit 1
}
pass1=$(zenity --password --title="Initial Setup" --text="Choose a password:" 2>/dev/null || true)
pass2=$(zenity --password --title="Initial Setup" --text="Confirm password:" 2>/dev/null || true)
[ -n "$pass1" ] && [ "$pass1" = "$pass2" ] || {
    zenity --error --text="Passwords do not match or are empty." 2>/dev/null || true
    exit 1
}
hostname=$(ask "Computer name (e.g. mypc):")
timezone=$(ask "Timezone (e.g. Asia/Shanghai; leave blank to skip):")
language=$(ask "Language: type 'zh' for Chinese, anything else for English:")

# 用管道把 6 个值按行传给 root 端脚本；-n 保证不弹密码提示（liveuser 免密 sudo）。
printf '%s\n' "$realname" "$username" "$pass1" "$hostname" "$timezone" "$language" \
    | sudo -n /usr/local/sbin/oem-apply
SCRIPT
chmod 0755 /usr/local/sbin/oem-firstboot
```

关键点：
- **密码不落盘、不进命令行**：真名/用户名/密码等经 stdin 管道传给 `oem-apply`，`chpasswd` 也从 stdin 读。Mint 27 beta 的 issue #242 就是因为向导把真名/密码拼进 shell 字符串，导致真名含引号时 `useradd` 失败、密码以句点结尾被拒——这里从根上避开。
- **不要写成 `sudo -n bash -s <<EOF <<<"..."`**：heredoc 和 herestring 同时重定向 stdin，后者会覆盖前者，`bash -s` 收到的会是数据而非脚本体，脚本根本不执行。必须用上面"独立脚本文件 + 管道"的写法。
- **必须禁用 `create-liveuser.service` 并删掉 autologin drop-in**：只 `userdel liveuser` 不够，下次开机它会被服务重新创建并继续自动登录；arch-mini 还多一步删 `/etc/sudoers.d/liveuser`，否则残留空密码用户的免密 sudo 条目。
- 真实用户加进 `wheel`，用**自己的密码** sudo（Arch 默认 sudoers 的 `%wheel` 需要密码），符合"交付后由用户掌控"的预期。

**第 3 步：让向导在 `liveuser` 桌面会话自动弹出**。用 XDG autostart（`liveuser` 的家目录是从 `/etc/skel` 复制的，放这里即可）：

```
mkdir -p /etc/skel/.config/autostart
cat > /etc/skel/.config/autostart/oem-firstboot.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=Initial Setup
Exec=/usr/local/sbin/oem-firstboot
Terminal=false
NoDisplay=true
X-GNOME-Autostart-enabled=true
EOF
```

因为 `/` 是持久磁盘且 `liveuser` 每次从 skel 重建家目录，这个 autostart 项在 OEM 阶段每次开机都会出现；向导完成后写了 `/etc/.oem-firstboot-done`，脚本第一行检测后直接退出，不再弹。

**第 4 步：交付前测试 / 重做**。在装好的系统里重跑向导（模拟最终用户）：

```
rm -f /etc/.oem-firstboot-done          # 清掉完成标记
systemctl enable --now create-liveuser.service   # 恢复 liveuser 自动创建
cat > /etc/lightdm/lightdm.conf.d/99-autologin.conf <<'EOF'
[Seat:*]
autologin-user=liveuser
autologin-user-timeout=0
EOF
reboot
```

若要**固化进 ISO**（让从这个 ISO 装出的系统自带 OEM 首次设置），在 `make chroot` 里执行上面第 1～3 步再 `make iso`；脚本内的 Live overlay 检测会保证 ISO 本身启动时不会误弹向导。若走的是 `test/install-iso-to-disk.sh` 装盘流程，向导和配置会随 rootfs 一起落到磁盘，首次开机即可用。

### 与 Mint OEM 的差异（如实说明）

- **不做家目录加密**：Mint 向导可选项 `Encrypt your home folder`（ecryptfs/LUKS），本方案未实现；需要时自行配置，别当成"少了一步就是 bug"。
- **向导是 shell + zenity**，不是 Mint 的 Python `live-installer` GUI；字段也少（无键盘布局、无加密），够用且依赖极小。
- **Mint 的 `/home/oem` 改动不保留**：本项目同理，`liveuser` 家目录每次从 skel 重建，定制请改 `/etc/skel`，别改 `/home/liveuser`。
- **完成标记是文件**：Mint 靠安装器状态判断，这里用 `/etc/.oem-firstboot-done`，语义一致、便于重做。
- **中文走 `locale.gen` + `locale-gen`**：Fedora 用 `langpacks-zh_CN`，Arch/Manjaro 需在 `/etc/locale.gen` 放开 `zh_CN.UTF-8` 后执行 `locale-gen`；中文字体按前文装 `wqy-zenhei`（extra 仓库）。

## 10. 验证清单

- [ ] `ping -c 3 archlinux.org` 通
- [ ] `df -h /run/archiso/cowspace`（Live 临时安装时）余量足够
- [ ] 四条 `pacman -S` 均无 `target not found`
- [ ] `ls /usr/share/xsessions/` 有 `cinnamon.desktop`
- [ ] `systemctl is-enabled create-liveuser.service` 为 `enabled`，脚本 `/usr/local/bin/create-liveuser` 有执行位；固化进 ISO 时 `id liveuser` 应**无**输出（开机才建）
- [ ] 开机后 `id liveuser` 有输出，`passwd -S liveuser` 显示空密码状态
- [ ] `/etc/lightdm/lightdm.conf.d/99-autologin.conf` 内容为 `[Seat:*]` + `autologin-user=liveuser` + `autologin-user-timeout=0`
- [ ] `systemctl is-active lightdm.service` 为 `active`，`systemctl get-default` 为 `graphical.target`
- [ ] 重启后自动进入桌面，`whoami` 为 `liveuser`、`echo $XDG_CURRENT_DESKTOP` 为 `X-Cinnamon`
- [ ] 桌面里中文正常显示
- [ ] `velocitty baobab gnome-disk-utility` 已安装（`pacman -Q` 可查）
- [ ] `systemctl is-enabled NetworkManager.service` 为 `enabled`、`systemd-networkd.service` 为 `disabled`，`/etc/systemd/network/20-wired.network` 已删除
- [ ] 网络设置面板不再提示"需要运行 NetworkManager"（坑 7）

## 快速安装命令合集（整段复制，一次回车）

如果你已确认网络可用、且是在 **chroot 内**（`make chroot` 进去后，或 `arch-chroot` 进磁盘系统），把下面**整个代码块**全选复制、粘贴到提示符后按一次回车即可。它依次完成：装包 → 切 NetworkManager → 建开机自动创建的 liveuser → 配 LightDM 自动登录 → 启用图形启动。所有步骤幂等，重跑安全。

- 代码块用 `bash <<'EOF'` 包住：粘贴后 bash 会一次性执行里面全部命令，中途无需再按键。
- **复制粘贴不经过输入法**，所以代码里的 `'EOF'`、`[Seat:*]`、`*` 等不会被转成全角，放心整段贴；若习惯在 VBox 控制台逐字手敲，则改用第 3～6 节的无引号短命令。
- 核心包装不上会**立即停**（`set -e`），方便定位；`velocitty` / `baobab` / `gnome-disk-utility` 是可选锦上添花，装失败不中断。

```
bash <<'EOF'
set -e

# 1) 核心包（Arch 与 Manjaro 通用；Manjaro 请先在普通系统里 sudo pacman -Syu）
pacman -S --noconfirm xorg-server
pacman -S --noconfirm cinnamon
pacman -S --noconfirm lightdm lightdm-gtk-greeter
pacman -S --noconfirm wqy-zenhei fontconfig
pacman -S --noconfirm networkmanager network-manager-applet
fc-cache -fv

# 2) 可选工具（失败不影响桌面）
pacman -S --noconfirm velocitty baobab gnome-disk-utility || true

# 3) 网络管理交给 NetworkManager（Cinnamon 网络面板需要）
systemctl enable NetworkManager.service
systemctl disable systemd-networkd.service || true
rm -f /etc/systemd/network/20-wired.network

# 4) 开机自动创建 liveuser（幂等，不固化用户进 ISO）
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

# 5) LightDM 自动登录 + 图形启动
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

# 6) 验证
ls /usr/share/xsessions/cinnamon.desktop
echo "=== Cinnamon ready. Type 'exit', then run 'make iso' (or reboot). ==="
EOF
```

若粘贴后报 `$'\r': command not found` 或 `set: -\r 无效选项`，说明剪贴板带进了 Windows 的 CRLF 行尾：把上面命令逐行手敲（用第 3～6 节短命令），或先在同一终端执行 `printf %s "$(cat)" | sed 's/\r$//'` 处理后重试。这是 Windows 复制到 Linux 终端的通用坑，与脚本本身无关。

若你的 ISO 是**从 SSH 连进去的磁盘系统**而非 chroot，把上面每处 `pacman -S` 和 `systemctl` 前加 `sudo`（若已按装盘流程锁定 root、改用普通用户）；ISO 的 Live 环境则直接用 root，不用加。
