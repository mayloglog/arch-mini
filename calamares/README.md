# arch-mini Calamares 安装器（实现）

这是 arch-mini 的 GUI 安装器实现（Calamares 配置 + 辅助脚本），对应**路线甲：解包 ISO 里的 squashfs**，完整保留桌面/中文等定制。

- 打包进 rootfs / 打 ISO 的完整步骤：[docs/calamares-installer.zh-CN.md](../docs/calamares-installer.zh-CN.md)
- 方案调研与路线对比：[docs/calamares-research.zh-CN.md](../docs/calamares-research.zh-CN.md)

## 文件

| 文件 | 装到 rootfs 的位置 | 作用 |
| --- | --- | --- |
| `settings.conf` | `/etc/calamares/settings.conf` | 模块序列、两个 shellprocess 实例、branding 指向 |
| `modules/*.conf` | `/etc/calamares/modules/` | 分区、解包、用户、locale、前后脚本 |
| `branding/arch-mini/` | `/etc/calamares/branding/arch-mini/` | 品牌文案（无图片依赖） |
| `scripts/calamares-before` | `/usr/local/bin/calamares-before` | Live 环境准备（chroot 前） |
| `scripts/calamares-final` | `/usr/local/bin/calamares-final` | 目标系统收尾（chroot 内） |
| `install.sh` | 不安装（一次性工具） | 把上面这些装进 rootfs |

## 快速使用

```bash
# 交互式：进入 make chroot 后
bash /root/calamares-bundle/install.sh --in-chroot
exit
make iso

# 非交互式：宿主机直接对 rootfs 操作
bash calamares/install.sh /path/to/new_building_os
bash ./build.sh --iso
```

**尚未实机验证**：本目录的配置格式与脚本逻辑已按 Calamares 上游核对并静态校验，但“VBox 里 GUI 分区 → 安装 → 重启进磁盘”需要实测一次。详见文档第 6 节。
