# 安装你生成的 ISO：两条路线的选择与操作

> 场景：`make iso` 已经产出 `dist/*.iso`，现在要把它变成一台能开机、能长期使用的系统。
> 本文讲清**两条本质不同的路线**——"解包你的 ISO"和"用安装器全新安装"，以及为什么 Arch 官方不推荐前者、Manjaro 的安装器能不能直接拿来用。按你的目标选一条即可。

## 1. 先分清两条路线

| | 路线 A：解包你的 ISO 到磁盘 | 路线 B：用安装器全新安装 |
| --- | --- | --- |
| **做什么** | 把 ISO 里的 `airootfs.sfs` 展开到目标分区，去掉 Live 专用配置，改造成磁盘系统 | 从软件源 `pacstrap` 一组包，重新装一个干净系统 |
| **保留你的定制吗** | ✅ 原样保留（桌面、主题、liveuser、`os-release` 全都在） | ❌ 不会自动保留，需写成安装器 profile / 包清单 / 本地仓库 |
| **速度快慢** | 快，纯本地解包，不需要网络 | 慢，要下载整套包（可用本地仓库缓解） |
| **官方态度** | ArchWiki 明确列为**非受支持**的安装方法 | ✅ 受支持 |
| **适合谁** | 自用、批量克隆相同机器、离线应急 | 交付给别人、要干净可升级的正式系统 |
| **本项目的工具** | `test/install-iso-to-disk.sh` | `archinstall`（TUI）或 Calamares（GUI） |

**一句话**：想把你精心定制的 ISO "原封不动搬到磁盘"，走 A；想要一个干净、规范、能放心 `pacman -Syu` 的正式系统，走 B。

## 2. 路线 A：用 `install-iso-to-disk.sh` 解包

项目自带的脚本就是把 Live ISO 改造成磁盘系统。它会：整盘 GPT 分区（EFI + 根分区）→ 挂载 ISO 解包 squashfs → 按 UUID 写 fstab → chroot 内去掉 archiso hook、重建 initramfs、装 GRUB → 结束时交互式设置 root 密码。

### 操作步骤

**第 1 步：改脚本开头的 ①~③ 三个路径**（用编辑器打开 `test/install-iso-to-disk.sh`）：

```
ISO_PATH="/路径/到/dist/你的iso"      # ① 改成 make iso 的产物
TARGET_DISK="/dev/sdX"                # ② 整盘，不是分区！会被完全清空
EFI_PART="/dev/sdX1"                  # ③ 分区名：sda/sdb 用 sdX1，nvme/nbd 用 sdXp1
ROOT_PART="/dev/sdX2"
```

> 分区命名规则：`/dev/sdb` 这类字母结尾的盘，分区是 `/dev/sdb1`；`/dev/nvme0n1`、`/dev/nbd0` 这类数字结尾的，分区要加 `p`，如 `/dev/nvme0n1p1`。

**第 2 步：确认目标盘不是系统盘**，然后执行：

```
sudo bash test/install-iso-to-disk.sh
```

脚本会 `lsblk` 列出目标盘并红色警告，**必须手输 `YES`** 才继续。结束时提示设置 root 密码——**一定要设**。

### 为什么必须设 root 密码

Live ISO 的 root 密码默认是 **`root`**（`mods/02-ssh-mod` 构建时设置，供 SSH 登录），PAM 还带 `nullok`（为自动登录的 liveuser 保留）。解包后的磁盘系统继承这套配置：**默认密码 `root` 是公开的，若还开放 SSH，等于裸奔**。脚本里的 `SET_ROOT_PASSWORD=1` 就是提示你改掉它。装好后建议再确认：

```
passwd -S root        # 应显示 P（已设密码），不是 NP（空密码）
```

### 已知代价（ArchWiki 的观点）

官方把"解包 `airootfs.sfs`"列为非受支持方法，理由值得知道：

- **配置是给 Live 用的**：自动登录、免密 sudo、临时网络配置会原样带进磁盘系统，需要手动清理（本项目脚本已处理引导和 initramfs，但 `create-liveuser` 这类自动登录服务要自己 `systemctl disable`）；
- **内核升级容易断**：内核是 Live 那份，缺少正常的包管理记录，`pacman -Syu` 升内核时可能出问题；
- **包数据库/权限**可能与正常安装的系统有细微不一致。

这些对自用机器通常可接受的——但如果你要交付给别人长期用，请走路线 B。

## 3. 路线 B：用安装器全新安装

### 3.1 archinstall（推荐，官方 TUI）

`archinstall` 是 Arch 官方维护的安装向导，已是官方 Live ISO 的一部分。启动官方 ISO（root 登录后）直接：

```
archinstall
```

它支持用 JSON 预填全部选项，适合批量/无人值守：

```
archinstall --config /path/to/config.json
```

**想把它加进你自己的 ISO**：把 `archinstall` 加进 `profiles/<distro>/packages.x86_64`，然后 `make iso` 重建即可。TUI 用 curses，依赖不多。

**离线安装**：`archinstall` 本质是走 pacman，所以它能不能离线取决于 pacman 有没有包源。做法是自建 `file://` 本地仓库（在一台联网机器上 `pacman -Syw --cachedir` + `repo-add`，把包和仓库数据库放进 ISO 或另一个 U 盘），在 `pacman.conf` 里加本地源、注释掉在线源。**没有"一键离线"开关**，且这不是某个单独的开关能解决的。

### 3.2 Calamares（GUI）

Calamares 是**发行版无关的安装框架**，纯 Arch 上能用（AUR 有 `calamares` 包），但它只是框架，必须配一套发行版自己的配置（`/etc/calamares/` 下的 `settings.conf`、各模块配置、branding）。

现成的 Arch 方案：

- **ALCI（Arch Linux Calamares Installer）**：提供完整的 Arch + Calamares ISO 和配置；
- **`archlinux-calamares`**（GitHub）：Arch 专用配置档，作者自己标注"问题较多、勿用于生产"，适合参考。

### 3.3 定制内容怎么带进去

安装器全新安装**不会**自动带上你在 ISO 里装的桌面和改的配置。要复现，需选一种：

1. **profile / 包清单**：archinstall 的 profile、Calamares 的 netinstall YAML，列出要装的包（如 `plasma`/`gnome`/`cinnamon`）；
2. **本地仓库**：把你定制用的包做成 `file://` 仓库，安装时一并装上；
3. **安装后脚本**：写一个脚本，chroot 后统一配置 liveuser 自动登录、`os-release`、主题等（就是各桌面文档里那些步骤）。

## 4. Manjaro 的安装器能直接拿来用吗？

**不能。** 关键要区分两件事：

- **Calamares 程序本身**是发行版无关的，纯 Arch 上能用；
- **Manjaro 的那套"配置"**是发行版强相关的，换到纯 Arch 会大面积失败。

Manjaro 安装器绑定的东西：

| Manjaro 特有组件 | 作用 | 为什么在 Arch 上失败 |
| --- | --- | --- |
| `[manjaro]` 仓库分支 + Manjaro 专属包 | pacman 模块按包名/仓库装包 | 包名和版本以 Manjaro 仓库为准，Arch 没有 |
| `mhwd` / `mhwd-db`（硬件检测） | 安装时自动装显卡驱动 | mhwd 不在 Arch 官方仓库，驱动 profile 依赖 Manjaro 的 db |
| Manjaro 内核包（`linux5xx` 等） | 内核选择页、initcpio 配置 | Arch 只有 `linux`，无版本化命名 |
| `manjaro-keyring` / `mirrorlist` / `release` | 签名、镜像、发行版标识 | keyring 和签名对不上 |
| Manjaro 的 buildiso / iso-profiles 包清单 | 决定装哪些包 | 清单里大量包在 Arch 解析失败 |

结论：**只搬 Calamares 二进制、然后重写整套 Arch 配置**才是可行做法——那等于做一套新配置，直接用上面 3.2 的 ALCI / `archlinux-calamares` 更省事。Manjaro 的配置可以当"怎么组织模块、怎么写 branding、怎么接 pacstrap"的**范例**读，别整包复用。

> 顺带一提：如果你的 **rootfs 来源是 manjaro**（`TARGET_DISTRO=manjaro`），那是在构建阶段用 Manjaro 的仓库和工具，和"用 Manjaro 安装器装系统"是两码事。各桌面文档里的「假如你拉取的源是 manjaro」一节讲的是前者。

## 5. 怎么选（决策速查）

- **自用、想保留定制、机器少** → 路线 A（`install-iso-to-disk.sh`），装完记得设 root 密码、关掉 liveuser 自动登录。
- **交付给别人、要干净可升级** → 路线 B + `archinstall`，定制内容写成 profile / 安装后脚本。
- **一定要图形安装界面** → 路线 B + Calamares，用 ALCI 这类纯 Arch 配置，不要搬 Manjaro 的。
- **完全离线** → 两条都可以：A 本来就离线；B 要自建 `file://` 本地仓库。

## 6. 验证清单

- [ ] 路线 A：目标盘选对（`lsblk` 确认不是系统盘），输过 `YES`，结束时设了 root 密码
- [ ] 路线 A：`passwd -S root` 显示 `P`；不需要的 liveuser 自动登录已 `systemctl disable`
- [ ] 路线 A：重启能从磁盘进系统，`findmnt -no SOURCE /` 显示磁盘分区而非 overlay
- [ ] 路线 B：定制内容（桌面、用户、主题）通过 profile / 脚本成功复现
- [ ] 路线 B：装完 `pacman -Syu` 能正常升级，内核更新后能正常开机
