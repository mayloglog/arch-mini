# ISO 打包前清理清单

> 目标：让 `make iso` 生成的 squashfs / ISO 干净整洁，不带构建残留与无用大文件。
> 执行位置：工程根目录（远程为 `/mnt/D/arch-mini/`），清理对象为 `new_building_os/`。
> 建议时机：退出 `make chroot`、挂载点已卸载之后，执行 `make iso` 之前。
> 下面每条命令独立可执行，按需要整段复制；**本文只列命令，不会自动执行删除**。

## 1. 构建与交互残留（推荐全清）

```bash
rm -f new_building_os/boot/initramfs-7.3-x86_64.img #pacstrap 装内核时生成的旧 systemd initrd，archiso.preset 只使用 initramfs-linux.img
rm -f new_building_os/etc/pacman.d/gnupg/pubring.gpg~ #pacman-key 的密钥环备份文件，约 1.4M
rm -f new_building_os/var/log/pacman.log #构建机装包日志，约 313K，会带出构建历史
rm -f new_building_os/root/.bash_history #chroot 交互命令历史
rm -rf new_building_os/root/.ssh #构建遗留的空 SSH 目录（当前为空，无密钥）
rm -rf new_building_os/root/mirror-rank #镜像测速临时目录，build.sh 已清理，若残留可删
rm -rf new_building_os/root/mods #chroot 内 mods 脚本副本，build.sh 已清理，若残留可删
rm -f new_building_os/var/lib/pacman/sync/*.part #下载中断留下的临时文件
rm -f new_building_os/var/lib/pacman/sync/*.db #镜像数据库约 9.6M，Live 内不用 pacman -S 装包时可删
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

| 路径 | 原因 |
|---|---|
| `new_building_os/var/cache/pacman/` | 宿主 `/dev/sda2` 的 bind mount，且 `build.sh` 的 `mksquashfs -e var/cache/pacman` 已排除，删了等于删宿主包缓存 |
| `new_building_os/boot/vmlinuz-7.3-x86_64` | `archiso.preset` 的 `ALL_kver` 指向它，ISO 启动必需 |
| `new_building_os/boot/initramfs-linux.img` | `archiso.preset` 的 `default_image`，含 busybox + archiso 运行时钩子 |
| `new_building_os/etc/mkinitcpio.d/archiso.preset` | `copy_kernel()` 从中读取精确内核/initramfs 路径 |
| `new_building_os/{dev,proc,sys,run}` 挂载点本身 | 先退出 chroot 让 `umount_chroot_fs` 卸载，不要直接删目录 |

## 效果预估

- 只做第 1 组：约省 25M，且 ISO 内不再有构建机日志与固定 machine-id。
- 加上第 2、3 组：约省 700–800M（压缩后 ISO 约省 200–300M）。
- 再做第 4 组 locale 精简：可再省数百 MB，但会牺牲非中英文语言支持。
