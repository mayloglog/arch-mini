# 装完桌面后再改 ISO 信息（系统名、版本、卷标等）

> 场景：已经用 `make chroot` 装好桌面、改完 rootfs，准备 `make iso` 收尾时，想再调整 ISO 层面的信息——文件名里的系统名/版本、ISO 卷标、启动菜单文字、压缩方式、语言等。
> 本文按 `build.sh` / `args.sh` / `customize.sh` 的实际代码梳理：**哪些改了 `make iso` 就生效、哪些必须重建 rootfs、哪些改了根本没用**。照表操作可避免"改完没变化"的困惑。

## 1. 一条规矩先记住

ISO 有**两层信息**，改错层就白改：

| 层 | 存哪 | 改完怎么生效 |
| --- | --- | --- |
| **ISO 外壳**（文件名、卷标、菜单、压缩） | `args.sh` + `profiles/<distro>/profiledef.sh` | 改完 `make iso` 重打包即可，**不用**重建 rootfs |
| **系统内部**（`/etc/os-release`、hostname、语言） | rootfs 里的文件（`new_building_os/`） | 要进 chroot 改，或重建 rootfs；`make iso` 不会动它们 |

`make iso` 每次都重新 `source ./args.sh`、重渲染启动菜单、重打 squashfs 和 ISO（`build.sh` 的 `--iso` 分支），所以**外壳层**的改动一定会被重新读进去。而 **rootfs 里已经固化的内容**，`make iso` 只是原样压缩，不会更新。

## 2. 改 ISO 外壳：`make customize` 后直接 `make iso`

最省事的做法是用 TUI，不用手编辑文件：

```
make customize
make iso
```

`make customize` 会依次问：目标发行版、小写系统名、可读名称、ISO 版本、ISO 卷标、SquashFS 压缩、Live 语言，并存回 `args.sh`。但注意下面的对照表——**TUI 里的每一项并非都真的作用于 ISO**。

### 字段生效对照表（据代码实测梳理）

| TUI 字段 / args.sh 变量 | 影响什么 | `make iso` 后生效？ |
| --- | --- | --- |
| `TARGET_NAME`（小写系统名） | ISO 文件名前缀 `<name>-<ver>-<date>-<arch>.iso` | ✅ 生效（`build.sh:22`） |
| `TARGET_BUILD_VERSION`（ISO 版本） | ISO 文件名中的版本段 | ✅ 生效（`build.sh:22`） |
| `ISO_LABEL`（卷标） | ISO 9660 卷标 `-V`、GRUB 菜单 `%ARCHISO_LABEL%` | ⚠️ **仅当不是默认值 `ARCH_MINI` 时生效**；等于默认值时会被 profile 的 `iso_label` 覆盖（`build.sh:209`） |
| `SQUASHFS_COMPRESSION`（压缩） | squashfs 压缩算法（xz/zstd/gzip/lzo） | ✅ 生效（`make_squashfs`） |
| `TARGET_DISTRO`（发行版） | 选 `profiles/<distro>/`：影响包清单、启动菜单模板、profile 元数据 | ⚠️ 仅 ISO 外壳部分随 `make iso` 变；**包清单/语言不重跑**，见第 4 节 |
| `TARGET_BUSINESS_NAME`（可读名称） | **实测：构建流程没有任何地方读取它** | ❌ 改了不生效，见第 5 节 |
| `LANGUAGES`（Live 语言） | rootfs 内的 locale、`/etc/locale.conf` | ❌ `make iso` 不生效，需重建 rootfs，见第 4 节 |

### ISO 卷标的特别注意

`args.sh` 里 `ISO_LABEL` 默认是 `ARCH_MINI`，而 `build.sh` 的 `read_profiledef()` 有这段：

```bash
if [[ -z ${ISO_LABEL+x} ]] || [[ "$ISO_LABEL" = "ARCH_MINI" ]]; then
    ISO_LABEL="$ISO_LABEL_PROFILE"
fi
```

意思是：**只要卷标还是 `ARCH_MINI`，就以 profile 的 `profiledef.sh` 里的 `iso_label` 为准**（archlinux profile 是 `ARCH_MINI`，manjaro 是 `MANJARO_MINI`）。想让 `make customize` 里填的卷标真正生效，填一个**不同于 `ARCH_MINI`** 的值；或者干脆直接改 `profiles/<distro>/profiledef.sh` 的 `iso_label`（见第 3 节）。

卷标校验规则：大写字母、数字、下划线，最多 32 字符（`customize.sh:53`）。填小写或带空格会报 `Invalid ISO label`。

## 3. 改 ISO 元数据（发布者/应用名/默认卷标）

`make customize` **不提供**这三项的入口，它们在 profile 的 `profiles/<distro>/profiledef.sh` 里：

```
iso_label="ARCH_MINI"
iso_publisher="arch-mini <https://github.com/mayloglog/arch-mini>"
iso_application="Arch Linux Live base"
```

改这里后 `make iso` 即生效（`build.sh:205-207` 读取，`pack_iso` 用 `-A` / `-publisher` / `-V` 写入 ISO）。常见需求：

- 改默认卷标：编辑 `iso_label`（也能绕开上一节的 `ARCH_MINI` 覆盖逻辑）；
- 改发布者、应用名：编辑 `iso_publisher` / `iso_application`；
- 启动菜单里显示的发行版文字：在 `profiles/<distro>/grub/grub.cfg` 和 `syslinux/syslinux.cfg` 里改菜单标题（不是这里）。

> 提醒：如果构建机上 profile 文件丢失，`render_bootloader()` 会回退到 `/usr/share/archiso/configs/releng/` 的官方模板，菜单文字和内核路径都会变（这也是之前 ISO 启动找不到 `vmlinuz-linux` 的根因）。改完菜单后确认 `make iso` 用的是项目自己的模板。

## 4. 哪些改动必须重建 rootfs

`make iso` 只对现有 `new_building_os/` 重新压缩，**不会**重新 pacstrap、不应用 mods、不改 rootfs 里的文件。所以下面这些改了要重建 rootfs：

**`LANGUAGES`（Live 语言）**：语言是在 `build_rootfs` → `apply_mods` 阶段由 `mods/01-base-mod` 读 `languages.conf` 写进 rootfs 的。改完语言后：

```
make customize      # 里头改语言
make chroot         # 重建/复用 rootfs 并重新应用 mods
make iso
```

注意 `make chroot` 复用已有 rootfs 时仍会重新 `apply_mods`，所以语言会更新；但如果想彻底干净，先 `make clean` 再 `make`（完整重建，代价是重新下载包）。

**`TARGET_DISTRO`（换发行版 profile）**：包清单、profile 的 airootfs 覆盖层都不同，`make iso` 不会重装包。换发行版必须完整重建：

```
make customize      # 里头选另一个 distro
make clean          # 删掉旧 rootfs（会丢 liveuser 等 chroot 内手工改动）
make                # 完整重建
```

**系统内部信息**：`/etc/os-release`、`/etc/hostname`、`/etc/issue` 这些来自 base 包，本项目**没有**用 `TARGET_NAME` / `TARGET_BUSINESS_NAME` 去改它们（`args.sh:24` 的注释说 `TARGET_NAME` 用于 hostname，但代码里并未实现——`build.sh` 只用它拼 ISO 文件名）。想让系统内部显示自定义名称/版本，只能进 chroot 手改：

先 `make chroot` 进入交互 chroot。Arch 的 `/etc/os-release` 是每行 `KEY=value` 的纯文本，用下面这些**不带引号**的短命令逐条改（把 `MyOS` / `1.0` / `myos` 换成你的值）：

```
sed -i s/^NAME=.*/NAME=MyOS/ /etc/os-release
sed -i s/^PRETTY_NAME=.*/PRETTY_NAME=MyOS/ /etc/os-release
sed -i s/^ID=.*/ID=myos/ /etc/os-release
echo VERSION_ID=1.0 >> /etc/os-release
echo MyOS > /etc/hostname
```

改完当场验证（两条都要看）：

```
cat /etc/os-release
. /etc/os-release && echo $PRETTY_NAME $VERSION_ID
```

第二条能正确打印出名字和版本，才说明格式合法。

**两个必须注意的坑**：

1. **名字用空格会输错命令**。上面 `sed` 不带引号，值里一旦有空格，shell 会把它拆成两段，sed 报 `unterminated s command`（和中文输入法转弯同类问题）。想要带空格的显示名（如 `My OS`）得用转义引号，命令变长：`sed -i s/^PRETTY_NAME=.*/PRETTY_NAME=\"My\ OS\"/ /etc/os-release`——更省事的是直接用无空格的 `MyOS`。
2. **带空格却不加引号会破坏文件**。若写成 `NAME=My OS`（无引号、有空格），`source /etc/os-release` 会报 `OS: command not found`，程序读不到系统名。所以要么无空格（推荐），要么用第 1 点的转义引号写法。

`/etc/issue` 是登录前提示文本，改法同理（用 `sed -i` 整行替换），一般不改也不影响。确认无误后 `exit` 退出 chroot，再 `make iso`。

> 注意：chroot 里的改动会被 `make iso` 原样打进 squashfs，所以这是持久的。但下次 `make clean` + 完整重建会丢失，除非把改动写成 mod 放进 `mods/`。

## 5. 关于 `TARGET_BUSINESS_NAME`（改了没用的那个字段）

`make customize` 里的 "Human-readable name" 写入 `args.sh` 的 `TARGET_BUSINESS_NAME`，但通读 `build.sh` 后确认：**构建流程没有任何地方读取这个变量**（只有 `args.sh` 定义和 `customize.sh` 读写它）。ISO 的 `-A`（application）和 `-publisher` 来自 `profiles/<distro>/profiledef.sh` 的 `iso_application` / `iso_publisher`，与该字段无关。

所以：

- 想改 ISO 里显示的产品名 → 改 `profiledef.sh` 的 `iso_application`（第 3 节）；
- 想改系统内部显示名 → 在 chroot 里改 `/etc/os-release`（第 4 节）；
- `TARGET_BUSINESS_NAME` 目前只是个被 TUI 保存、但未被消费的字段，改它不会有任何可见效果。这是代码现状，不是你操作错了。

## 6. 装完桌面后的推荐收尾顺序

典型流程（chroot 里装好 Cinnamon/KDE/GNOME，最后定稿 ISO 信息）：

```
# 1. 定制桌面（在 chroot 里装包、写自动登录配置）
make chroot
# ... 装桌面、配置 liveuser 自动登录（见各桌面文档）...
exit

# 2. 定稿 ISO 外壳信息
make customize        # 改小写名、版本、卷标（≠ARCH_MINI）、压缩
# 或直接编辑 profiles/<distro>/profiledef.sh 改卷标/发布者/应用名

# 3. 重打包
make iso

# 4. 验证产物
ls -lh dist/          # 文件名应是新 name-version-date-arch.iso
```

`make iso` 幂等，改几次信息就重打几次，rootfs 不会被破坏。只有涉及语言、发行版、系统内部信息时才需要回到第 4 节的重建流程。

## 7. 验证清单

- [ ] `cat args.sh | grep -E 'TARGET_NAME|TARGET_BUILD_VERSION|ISO_LABEL|SQUASHFS_COMPRESSION'` 是你要的值
- [ ] 卷标若非默认，`ISO_LABEL` 的值不等于 `ARCH_MINI`（否则被 profile 覆盖）
- [ ] `ls dist/` 的文件名含新的系统名与版本
- [ ] 挂载 ISO 检查卷标与元数据：`sudo mount -o loop dist/<新iso> /mnt/isocheck` 后看 `blkid /dev/loop*` 的 `LABEL`
- [ ] 启动 ISO，GRUB 菜单文字与内核参数符合预期
- [ ] 需要系统内部改名时，进 chroot 确认 `/etc/os-release` 已改（`make iso` 前完成）
