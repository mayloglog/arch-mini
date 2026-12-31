# ISO 打包前清理清单

> 目标：让 `make iso` 生成的 squashfs / ISO 干净整洁，不带构建残留与无用大文件。
> 清理分两档：**日常清理**（平时更新维护后，见「日常清理命令」）与**打包前深度清理**（下方「推荐：在 chroot 内执行」或宿主侧第 1–5 组）。
> 执行方式二选一：**推荐在 chroot 内执行**（下方「推荐」章节），或在工程根目录（假设你的路径为远程 `/mnt/D/arch-mini/`，请按实际替换）直接操作 `new_building_os/`（第 1–5 组）。
> 建议时机：执行 `make iso` 之前；chroot 版可在 `make chroot` 会话里清理完直接 `exit`。
> 下面每条命令独立可执行，按需要整段复制；**本文只列命令，不会自动执行删除**。

## 日常清理命令（平时更新维护后，可反复执行）

适用场景：在 `make chroot` 里执行过 `pacman -Syu`、增删软件包、修改配置或更新内核之后，准备再次 `make iso` 之前；也适合每次维护后顺手清理。**只清缓存、日志与交互残留，不删文档 / 开发头文件 / 语言包 / 固件，也不删 pacman 数据库**，因此清完仍可继续 `pacman -S` 装包或编译，无需先 `pacman -Sy`。

进入方式（假设你的远程工程目录为 `/mnt/D/arch-mini/`）：

```bash
make chroot #进入 rootfs；退出时自动卸载 /dev /proc /sys /run 与包缓存 bind mount
```

在 chroot 内的 root shell 中执行：

```bash
# 1) 更新内核后清掉多余的 initramfs（保留 archiso.preset 指定的 default_image）
find /boot -maxdepth 1 -type f -name 'initramfs-*.img' ! -path "$(awk -F"'" '/^default_image=/{print $2; exit}' /etc/mkinitcpio.d/archiso.preset)" -delete #从 preset 读取 ISO 实际使用的 initrd，与内核版本无关
# 2) 清 pacman 下载缓存：仅当 /var/cache/pacman 不是宿主 bind mount 时才执行
#    本地构建默认 bind 挂载 ./pacman-cache，必须跳过，否则会删掉宿主的包缓存
mountpoint -q /var/cache/pacman || pacman -Sc --noconfirm #-Sc 只清未安装包的缓存；想全清可换 -Scc
# 3) 清下载中断残留与密钥环备份
rm -f /var/lib/pacman/sync/*.part /etc/pacman.d/gnupg/pubring.gpg~
# 4) 清构建/交互残留与 systemd 日志
rm -f /var/log/pacman.log /root/.bash_history
rm -rf /root/mirror-rank /root/mods /root/.ssh
journalctl --vacuum-time=7d >/dev/null 2>&1 || true #chroot 内若无 journal 目录则自动跳过
# 5) 清可重建的运行时缓存（必须排除 /var/cache/pacman，以及 /proc /sys /dev /run）
find / -path /var/cache/pacman -prune -o -path /proc -prune -o -path /sys -prune -o -path /dev -prune -o -path /run -prune -o -type d -name __pycache__ -prune -exec rm -rf {} +
rm -rf /var/cache/fontconfig /var/cache/ldconfig
# 6) 清空固定 machine-id，避免所有 Live 实例共用同一 ID（清空而非删除）
: > /etc/machine-id
```

> 准备发布最终 ISO 时，再执行下方「打包前深度清理」进一步缩小体积。
> 宿主侧直接操作 `new_building_os/` 时，把上面所有绝对路径前加 `new_building_os` 即可（例如 `/var/cache/pacman` → `new_building_os/var/cache/pacman`，`mountpoint -q` 同样适用）；绝对不能删的路径见「绝对不要删」。

## 推荐：在 chroot 内执行（更安全）

chroot 的根就是 `new_building_os/`，命令里全部使用 `/boot`、`/usr/share` 等绝对路径，**即使漏写前缀也删不到宿主系统**（宿主侧若漏写 `new_building_os/` 会真删宿主目录）。另外 chroot 内只需按绝对路径操作，不必反复拼接 `new_building_os/`。

进入方式（假设你的远程工程目录为 `/mnt/D/arch-mini/`）：

```bash
make chroot #进入 rootfs；退出时自动卸载 /dev /proc /sys /run 与包缓存 bind mount
```

在 chroot 内的 root shell 中执行下面四组：

```bash
find /boot -maxdepth 1 -type f -name 'initramfs-*.img' ! -path "$(awk -F"'" '/^default_image=/{print $2; exit}' /etc/mkinitcpio.d/archiso.preset)" -delete #从 archiso.preset 读取 ISO 实际使用的 initrd 并保留，删除其余 initramfs（含 pacstrap 装内核生成的旧 systemd initrd），与内核版本无关
rm -f /etc/pacman.d/gnupg/pubring.gpg~ #pacman-key 的密钥环备份文件，约 1.4M
rm -f /var/log/pacman.log #构建机装包日志，约 313K，会带出构建历史
rm -f /root/.bash_history #chroot 交互命令历史
rm -rf /root/.ssh #构建遗留的空 SSH 目录（当前为空，无密钥）
rm -rf /root/mirror-rank #镜像测速临时目录，build.sh 已清理，若残留可删
rm -rf /root/mods #chroot 内 mods 脚本副本，build.sh 已清理，若残留可删
rm -f /var/lib/pacman/sync/*.part #下载中断留下的临时文件
rm -f /var/lib/pacman/sync/*.db #镜像数据库约 9.6M，Live 内不用 pacman -S 装包时可删；删后若还要装包（如 Calamares 安装器），须先 pacman -Sy 重建数据库
: > /etc/machine-id #清空固定 machine-id，避免所有 Live 实例共用同一 ID（清空而非删除）
find / -path /var/cache/pacman -prune -o -type d -name __pycache__ -prune -exec rm -rf {} + #Python 字节码缓存，197 个目录约 85.4M；必须排除 /var/cache/pacman（宿主包缓存 bind mount）
rm -rf /var/cache/fontconfig #字体配置缓存约 164K，首次启动可重建
rm -rf /var/cache/ldconfig #动态链接器缓存约 72K，首次启动可重建
rm -rf /usr/share/doc #软件包自带文档，约 80M
rm -rf /usr/share/man #man 手册页，约 77M
rm -rf /usr/share/help #应用帮助文档，约 44M
rm -rf /usr/share/gtk-doc #GTK API 文档，约 21M
rm -rf /usr/share/info #GNU info 文档，约 14M
rm -rf /usr/include #C/C++ 开发头文件，约 216M
rm -rf /usr/lib/gcc #GCC 编译器内部文件，约 182M
rm -rf /usr/share/gir-1.0 #GObject Introspection 开发元数据，约 110M
find /usr/share/locale -mindepth 1 -maxdepth 1 -type d ! -name 'en*' ! -name 'zh*' ! -name 'C' -exec rm -rf {} + #只保留中英文语言包，原 283 种语言共 418M
rm -f /usr/lib/firmware/nvidia/ga102/gsp/gsp-570.144.bin.zst #NVIDIA GSP 固件，单个 51M，无对应显卡可删
rm -f /usr/lib/firmware/nvidia/ga102/gsp/gsp-535.113.01.bin.zst #NVIDIA GSP 旧固件，约 26M
rm -f /usr/lib/firmware/nvidia/tu102/gsp/gsp-570.144.bin.zst #NVIDIA GSP 固件，约 14M
rm -f /usr/lib/firmware/nvidia/tu102/gsp/gsp-535.113.01.bin.zst #NVIDIA GSP 旧固件，约 13M
```

> 第 5 组的 `work/` 在工程根目录、chroot 内不可见，仍需退出 chroot 后在宿主侧执行。
> 同样不要盲删 `/usr/share/icons`；`/var/cache/pacman` 是宿主包缓存的 bind mount，**即使在 chroot 内也绝不能删**。

> **宿主侧直接执行（备选）**：以下第 1–5 组与上面 chroot 版等价，任选其一，勿混用。

## 1. 构建与交互残留（推荐全清）

```bash
find new_building_os/boot -maxdepth 1 -type f -name 'initramfs-*.img' ! -path "new_building_os$(awk -F"'" '/^default_image=/{print $2; exit}' new_building_os/etc/mkinitcpio.d/archiso.preset)" -delete #同上，宿主侧写法：从 preset 读取要保留的 initramfs，删除其余，升级内核后无需改命令
rm -f new_building_os/etc/pacman.d/gnupg/pubring.gpg~ #pacman-key 的密钥环备份文件，约 1.4M
rm -f new_building_os/var/log/pacman.log #构建机装包日志，约 313K，会带出构建历史
rm -f new_building_os/root/.bash_history #chroot 交互命令历史
rm -rf new_building_os/root/.ssh #构建遗留的空 SSH 目录（当前为空，无密钥）
rm -rf new_building_os/root/mirror-rank #镜像测速临时目录，build.sh 已清理，若残留可删
rm -rf new_building_os/root/mods #chroot 内 mods 脚本副本，build.sh 已清理，若残留可删
rm -f new_building_os/var/lib/pacman/sync/*.part #下载中断留下的临时文件
rm -f new_building_os/var/lib/pacman/sync/*.db #镜像数据库约 9.6M，Live 内不用 pacman -S 装包时可删；删后若还要装包（如 Calamares 安装器），须先 pacman -Sy 重建数据库
: > new_building_os/etc/machine-id #清空固定 machine-id，避免所有 Live 实例共用同一 ID（清空而非删除）
```

## 2. 缓存与字节码（推荐清理）

```bash
find new_building_os -path new_building_os/var/cache/pacman -prune -o -type d -name __pycache__ -prune -exec rm -rf {} + #Python 字节码缓存，197 个目录约 85.4M，运行时自动重建
rm -rf new_building_os/var/cache/fontconfig #字体配置缓存约 164K，首次启动可重建
rm -rf new_building_os/var/cache/ldconfig #动态链接器缓存约 72K，首次启动可重建
```

## 3. 文档与开发文件（按需清理，不影响桌面运行）

```bash
rm -rf new_building_os/usr/share/doc #软件包自带文档，约 80M
rm -rf new_building_os/usr/share/man #man 手册页，约 77M
rm -rf new_building_os/usr/share/help #应用帮助文档，约 44M
rm -rf new_building_os/usr/share/gtk-doc #GTK API 文档，约 21M
rm -rf new_building_os/usr/share/info #GNU info 文档，约 14M
rm -rf new_building_os/usr/include #C/C++ 开发头文件，约 216M
rm -rf new_building_os/usr/lib/gcc #GCC 编译器内部文件，约 182M
rm -rf new_building_os/usr/share/gir-1.0 #GObject Introspection 开发元数据，约 110M
```

## 4. 本地化与固件（体积大头，谨慎按需）

```bash
find new_building_os/usr/share/locale -mindepth 1 -maxdepth 1 -type d ! -name 'en*' ! -name 'zh*' ! -name 'C' -exec rm -rf {} + #只保留中英文语言包，原 283 种语言共 418M
rm -f new_building_os/usr/lib/firmware/nvidia/ga102/gsp/gsp-570.144.bin.zst #NVIDIA GSP 固件，单个 51M，无对应显卡可删
rm -f new_building_os/usr/lib/firmware/nvidia/ga102/gsp/gsp-535.113.01.bin.zst #NVIDIA GSP 旧固件，约 26M
rm -f new_building_os/usr/lib/firmware/nvidia/tu102/gsp/gsp-570.144.bin.zst #NVIDIA GSP 固件，约 14M
rm -f new_building_os/usr/lib/firmware/nvidia/tu102/gsp/gsp-535.113.01.bin.zst #NVIDIA GSP 旧固件，约 13M
```

> 注意：`usr/share/icons` 约 308M，是桌面图标主题依赖，**不要盲删**；精简 `locale` 后非中英文 locale 下部分程序会缺翻译。

## 5. 工程目录中间产物（不在 ISO 内，仅为释放磁盘）

```bash
rm -rf work/iso-root work/efi-tmp work/grub-embed.cfg #上次打包的中间产物，make iso 会自动重建
```

> `pacman-cache/` 约 3.7G（1720 个包）是本地包缓存，删了下次构建要重新下载，**建议保留**。

## 绝对不要删

> 表中 `new_building_os/` 前缀在 chroot 内去掉即为对应路径（如 `/var/cache/pacman/`）。

| 路径 | 原因 |
|---|---|
| `new_building_os/var/cache/pacman/` | 宿主 `/dev/sda2` 的 bind mount，且 `build.sh` 的 `mksquashfs -e var/cache/pacman` 已排除，删了等于删宿主包缓存 |
| `new_building_os/boot/vmlinuz-7.3-x86_64` | `archiso.preset` 的 `ALL_kver` 指向它，ISO 启动必需 |
| `new_building_os/boot/initramfs-linux.img` | `archiso.preset` 的 `default_image`，含 busybox + archiso 运行时钩子 |
| `new_building_os/etc/mkinitcpio.d/archiso.preset` | `copy_kernel()` 从中读取精确内核/initramfs 路径 |
| `new_building_os/{dev,proc,sys,run}` 挂载点本身 | 先退出 chroot 让 `umount_chroot_fs` 卸载，不要直接删目录 |

> 内核升级说明：`write_archiso_preset()` 固定 `default_image='/boot/initramfs-linux.img'`，而 `ALL_kver` 随 `/usr/lib/modules/` 下内核版本变化（如 `/boot/vmlinuz-7.3-x86_64`）。**不要写 `rm -f /boot/initramfs-*.img`**，那会连 ISO 正在用的 `initramfs-linux.img` 一起删掉；用上面的动态白名单命令即可，升级内核后不用改。多内核并存时旧 `/boot/vmlinuz-*` 与 `/usr/lib/modules/<kver>` 也不宜盲删，交给 `pacman -Sc` / `mhwd-kernel -r` 处理。

## 效果预估

- 只做第 1 组：约省 25M，且 ISO 内不再有构建机日志与固定 machine-id。
- 加上第 2、3 组：约省 700–800M（压缩后 ISO 约省 200–300M）。
- 再做第 4 组 locale 精简：可再省数百 MB，但会牺牲非中英文语言支持。
