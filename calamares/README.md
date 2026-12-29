# arch-mini Calamares 安装器（实现）

这是 arch-mini 的 GUI 安装器实现（Calamares 配置 + 辅助脚本），对应**路线甲：解包 ISO 里的 squashfs**，完整保留桌面/中文等定制。

因为 Arch/Manjaro 官方安装器需要自写配置，本目录附带一个已经写好、可以直接使用的安装器：在 chroot 阶段手动拷贝 `calamares/` 文件夹到 chroot 中，直接运行 `install.sh` 即可为 ISO 添加一个名为 **Install Linux** 的安装器。

- 打包进 rootfs / 打 ISO 的完整步骤：[docs/calamares-installer.zh-CN.md](../docs/calamares-installer.zh-CN.md)
- 方案调研与路线对比：[docs/calamares-research.zh-CN.md](../docs/calamares-research.zh-CN.md)

## 文件

| 文件 | 装到 rootfs 的位置 | 作用 |
| --- | --- | --- |
| `settings.conf` | `/etc/calamares/settings.conf` | 模块序列、两个 shellprocess 实例、branding 指向 |
| `modules/*.conf` | `/etc/calamares/modules/` | 欢迎页分区指引（`welcome.conf`）、分区、解包、用户、locale、前后脚本 |
| `branding/arch-mini/` | `/etc/calamares/branding/<arch-mini 或 manjaro-mini>/` | 品牌文案与 `icon.svg`（Calamares 3.4.2 必须有非空 productIcon）；`install.sh` 按 `/etc/os-release` 自动识别发行版并生成对应名称，同时更新 `settings.conf` 的 `branding:` |
| `scripts/calamares-before` | `/usr/local/bin/calamares-before` | Live 环境准备（chroot 前） |
| `scripts/calamares-final` | `/usr/local/bin/calamares-final` | 目标系统收尾（chroot 内） |
| `install.sh` | 不安装（一次性工具） | 把上面这些装进 rootfs |

## 快速使用

```bash
# 交互式：进入 make chroot 后
bash /root/calamares-bundle/install.sh
exit
make iso

# 非交互式：宿主机直接对 rootfs 操作
bash calamares/install.sh /path/to/new_building_os
bash ./build.sh --iso
```

在 Live 系统里直接预览 GUI：`bash install.sh --live`（重启即失效）。

**已在 Calamares 3.4.2 Live CD 上实测 GUI 启动与 56 个模块加载正常**；但“GUI 分区 → 安装 → 重启进磁盘”全流程仍需实测。详见文档第 6 节。
