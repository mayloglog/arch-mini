# 把 LightDM 登录界面改成 Linux Mint 风格（桌面背景 + 半透明登录窗口）

> 目标效果：开机后不是纯黑背景 + 白色登录框，而是像 Linux Mint 那样**以桌面壁纸铺满全屏，中央为半透明深色登录卡片**，显示用户头像、密码框、主机名与电源按钮。
> 
> 适用：arch-mini / manjaro-mini 使用 **LightDM + Cinnamon**（或 XFCE 等 LightDM 会话）安装的磁盘系统。Live ISO 因 `liveuser` 自动登录，平时不会显示登录界面，但把配置固化进 rootfs 后，安装出的磁盘系统直接生效。
> 
> 配置键位已对照上游 `slick-greeter 2.2.15` 源码核实（假设你的本地克隆路径为 `D:\GitHub\slick-greeter`，远程 Manjaro `extra` 包 `lightdm-slick-greeter 2.2.15-1` 同版本；路径请按实际替换）。

---

## 1. 现状与原理

默认外观为 `lightdm-gtk-greeter` 的默认外观：

- 已装包只有 `lightdm 1:1.33.1-1` + `lightdm-gtk-greeter 1:2.0.9-2`；
- `/etc/lightdm/lightdm.conf` 未指定 `greeter-session`，LightDM 回退到默认 greeter；
- `/etc/lightdm/lightdm-gtk-greeter.conf` 的 `background` 等项全部被注释，因此是纯黑背景 + 默认 GTK 白框。

Linux Mint 的效果并非靠桌面壁纸设置，而是由 **greeter 程序**决定：

| 组件      | Mint 的做法                                                                                 | arch-mini 现状          |
| ------- | ---------------------------------------------------------------------------------------- | --------------------- |
| greeter | `lightdm-slick-greeter`（Mint 官方开发，Arch/Manjaro `extra` 仓库有打包）                            | `lightdm-gtk-greeter` |
| 背景      | `/etc/lightdm/slick-greeter.conf` 的 `background=` 指定单张图片或纯色，按 cover 方式铺满裁切               | 未配置，纯黑                |
| 半透明登录卡片 | slick-greeter **源码自带**：圆角 + 背景模糊 + `rgba(0.1, 0.1, 0.1, 0.55)` 深色半透明面板；GTK3 主题只负责控件/字体配色 | GTK3 默认白框，不透明         |
| 图形配置工具  | `lightdm-settings`（可选）                                                                   | 无                     |

**结论**：换成 `lightdm-slick-greeter` 并给它指定壁纸与主题，是获得 Mint 样式最直接、最稳定的方式；仅给 `lightdm-gtk-greeter` 加背景只能解决黑底，白色不透明登录框依旧。

---

## 2. 方案 A（推荐）：安装 lightdm-slick-greeter

以下命令在**已装好的磁盘系统**中执行（用户已在 `wheel` 组，可用 `sudo`）；若在 chroot 中操作，直接以 root 执行、去掉 `sudo`。

### 第 1 步：安装 greeter 与可选配置工具

```bash
sudo pacman -S --noconfirm lightdm-slick-greeter
# 可选：图形化设置工具（能直接选壁纸/主题，需 polkit）
sudo pacman -S --noconfirm lightdm-settings numlockx
```

目标机仓库已核实存在：`lightdm-slick-greeter 2.2.15-1`（Manjaro `extra`，上游 `github.com/linuxmint/slick-greeter`）、`lightdm-settings 2.1.5-1`。

### 第 2 步：准备登录壁纸

壁纸文件需放在 root 可读的固定路径（不要放用户家目录，greeter 以 `lightdm` 用户运行）：

```bash
sudo mkdir -p /usr/share/backgrounds/arch-mini
# 例：从系统自带 GNOME 壁纸挑一张，或把自己准备的 jpg/png 复制进去
sudo cp /usr/share/backgrounds/gnome/adwaita-day.jpg /usr/share/backgrounds/arch-mini/login.jpg
sudo chmod 644 /usr/share/backgrounds/arch-mini/login.jpg
```

若已有自定义壁纸（例如 Win11Fluent 主题包里的图片），直接 `cp` 到 `/usr/share/backgrounds/arch-mini/login.jpg` 即可。

> `background=` 只接受**单个图片文件路径**或**颜色值**（如 `#772953`），不接受目录，也不支持自动轮换；源码在 `src/background.vala` 中先尝试 `Gdk.RGBA.parse()`，失败后用 `Gdk.Pixbuf.from_file()` 读取单文件。

### 第 3 步：切换 greeter（用 drop-in，不改主配置）

先确认打包方安装的 xgreeter 会话名：

```bash
ls /usr/share/xgreeters/
```

上游 `data/slick-greeter.desktop` 与 Debian 包对应 `greeter-session=slick-greeter`；Arch/Manjaro 打包常改名为 `lightdm-slick-greeter.desktop`，对应 `greeter-session=lightdm-slick-greeter`。**以 `/usr/share/xgreeters/` 下实际 `.desktop` 文件名为准**（去掉 `.desktop` 后缀）。

```bash
sudo mkdir -p /etc/lightdm/lightdm.conf.d
sudo tee /etc/lightdm/lightdm.conf.d/99-greeter.conf >/dev/null <<'EOF'
[Seat:*]
greeter-session=lightdm-slick-greeter
EOF
```

`lightdm.conf.d/*.conf` 会覆盖 `/etc/lightdm/lightdm.conf` 中的同名键；只写需要的键，升级 LightDM 时不会被覆盖。若你的系统里是 `slick-greeter.desktop`，把上面的值改成 `slick-greeter`。

### 第 4 步：设置背景与登录框位置

```bash
sudo tee /etc/lightdm/slick-greeter.conf >/dev/null <<'EOF'
[Greeter]
background=/usr/share/backgrounds/arch-mini/login.jpg
background-color=#1c1c1c
draw-user-backgrounds=false
content-align=center
show-hostname=true
theme-name=Mint-Y-Dark
icon-theme-name=Mint-Y
font-name=Noto Sans CJK SC 11
EOF
```

关键项说明（完整键位见 `src/settings.vala` 的 `apply_conf_settings()` 与 `data/x.dm.slick-greeter.gschema.xml`）：

| 键                                                                         | 类型 / 默认                          | 作用                                           |
| ------------------------------------------------------------------------- | -------------------------------- | -------------------------------------------- |
| `background`                                                              | 字符串 / 空                          | 壁纸路径（单张图片）或颜色值；留空则回退到 `background-color`     |
| `background-color`                                                        | 字符串 / `#000000`                  | 壁纸加载完成前的兜底纯色（`#main-window` 背景），建议设为壁纸主色避免闪黑 |
| `draw-user-backgrounds`                                                   | 布尔 / `true`                      | 设 `false` 才固定用上面的壁纸；`true` 会优先用各用户自己的桌面壁纸    |
| `content-align`                                                           | `left`/`center`/`right` / `left` | 登录卡片水平对齐；Mint 居中观感用 `center`                 |
| `stretch-background-across-monitors`                                      | 布尔 / `false`                     | `false` 每块屏幕各自铺满同一张图；`true` 跨所有屏幕拉伸成一张大背景    |
| `show-hostname`                                                           | 布尔 / `true`                      | 在顶栏显示主机名（Mint 默认样式）                          |
| `show-clock` / `show-power` / `show-keyboard` / `show-a11y` / `show-quit` | 布尔 / `true`                      | 顶栏时钟、电源、键盘、无障碍与退出菜单开关                        |
| `logo` / `other-monitors-logo`                                            | 字符串 / 空                          | 背景左下角发行的 Logo、其他显示器居中 Logo                   |
| `enable-hidpi`                                                            | `on`/`off`/`auto` / `auto`       | HiDPI 支持                                     |
| `only-on-monitor`                                                         | 字符串 / `auto`                     | 登录界面显示在哪个显示器，`-1` 表示跟随鼠标                     |
| `theme-name`                                                              | 字符串 / `Adwaita`                  | 登录窗口 GTK3 主题（控件/字体配色）                        |
| `icon-theme-name` / `cursor-theme-name`                                   | 字符串 / `gnome` / `default`        | 用户头像与电源图标、光标主题                               |
| `font-name`                                                               | 字符串 / `Ubuntu 11`                | 登录界面字体；中文用户建议保留 CJK 字体                       |
| `hidden-users` / `group-filter`                                           | 字符串列表 / 空                        | 隐藏指定用户（按 Ctrl+Alt+Shift 显示）、只显示指定组成员         |
| `clock-format`                                                            | 字符串 / `%H:%M`                    | 顶栏时钟格式，如 `%l:%M %p`                          |
| `onscreen-keyboard` / `activate-numlock`                                  | 布尔 / `false`                     | 屏幕键盘（需 onboard）、开机 NumLock（需 `numlockx`）     |

> **注意**：上游 slick-greeter **没有 `background-fit` 键**（那是 `lightdm-gtk-greeter` 的配置项）。`src/background.vala` 的 `scale()` 固定按 cover 语义处理：按高度缩放裁切左右，或按宽度缩放裁切上下，居中填满屏幕，无需也无法配置 `contain`/`tile`/`stretch`。

**关于主题与半透明**：

- 半透明卡片**不是靠 GTK3 主题实现的**：`src/dash-box.vala` 在绘制登录面板时先用圆角裁切绘制模糊背景，再叠加 `rgba(0.1, 0.1, 0.1, 0.55)` 深色填充与 `rgba(0.4, 0.4, 0.4, 0.4)` 细边框，因此只要用 slick-greeter 就自带 Mint 式磨砂半透明效果；
- `theme-name` 只影响输入框、按钮、文字等 GTK3 控件配色。Mint 原装使用 `Mint-Y-Dark` / `Mint-Y`（来自 `mint-themes`），Arch/Manjaro 仓库可装；若项目用 Win11Fluent GTK3 主题，直接把 `theme-name` 换成对应主题名即可；
- 若当前系统没有 `Mint-Y-Dark`，先 `sudo pacman -S --noconfirm mint-themes mint-y-icons`（或在 `lightdm-settings` 里选一个现有深色 GTK3 主题），避免退回默认亮色主题不协调；
- 若确实想调整卡片透明度/圆角，需要改 slick-greeter 源码 `src/dash-box.vala` 中的 `set_source_rgba (0.1, 0.1, 0.1, 0.55)` 与 `CairoUtils.rounded_rectangle()` 后重新编译，而不是改主题 CSS。
- 想让用户当前壁纸与 GTK 主题自动套用到登录界面，不需要手工改这些值，直接运行第 5 节的一键同步脚本即可。

### 第 5 步：重启验证

```bash
sudo systemctl restart lightdm.service
```

生效后应看到全屏壁纸 + 半透明登录卡片。若仍为旧界面或不显示，查日志：

```bash
grep -rn 'greeter-session' /etc/lightdm/          # 确认 drop-in 生效
ls /usr/share/xgreeters/                           # 确认会话名与 99-greeter.conf 一致
tail -50 /var/log/lightdm/seat0-greeter.log       # greeter 真正报错位置
journalctl -u lightdm.service -n 30 --no-pager
```

> 注意：`systemctl restart lightdm` 会结束当前图形会话，请先保存工作；也可以直接重启机器验证。不想重启 lightdm 时，可在当前 X 会话里运行 `slick-greeter --test-mode` 预览（见 `data/slick-greeter.8`）。

---

## 3. 方案 B（备选）：继续使用 lightdm-gtk-greeter

不想装新包时，可只给现有 greeter 加背景，但**登录框仍是 GTK3 默认白色不透明卡片**，只能算"有背景"，达不到 Mint 的半透明效果：

```bash
sudo tee -a /etc/lightdm/lightdm-gtk-greeter.conf >/dev/null <<'EOF'

[greeter]
background=/usr/share/backgrounds/arch-mini/login.jpg
background-fit=cover
user-background=false
theme-name=Adwaita-Dark
EOF
sudo systemctl restart lightdm.service
```

`lightdm-gtk-greeter.conf` 默认所有键都在注释里，追加 `[greeter]` 段即可覆盖；修改前确认文件里没有另一个未注释的 `[greeter]` 段。注意 `background-fit=cover` **仅在 `lightdm-gtk-greeter` 有效**，不能写进 `slick-greeter.conf`。要半透明白框，仍需给 `Adwaita-Dark`/自定义 GTK3 主题补 CSS，成本高于直接换 slick-greeter。

---

## 4. 一键配置（方案 A，幂等）

适用于已装好的磁盘系统或 chroot（chroot 内去掉 `sudo`）：

```bash
sudo pacman -S --noconfirm lightdm-slick-greeter mint-themes mint-y-icons
sudo mkdir -p /usr/share/backgrounds/arch-mini /etc/lightdm/lightdm.conf.d
[ -f /usr/share/backgrounds/arch-mini/login.jpg ] || \
  sudo cp /usr/share/backgrounds/gnome/adwaita-day.jpg /usr/share/backgrounds/arch-mini/login.jpg
sudo chmod 644 /usr/share/backgrounds/arch-mini/login.jpg

# 按 /usr/share/xgreeters/ 下实际文件名选择会话名（Arch/Manjaro 通常为 lightdm-slick-greeter）
sudo tee /etc/lightdm/lightdm.conf.d/99-greeter.conf >/dev/null <<'EOF'
[Seat:*]
greeter-session=lightdm-slick-greeter
EOF

sudo tee /etc/lightdm/slick-greeter.conf >/dev/null <<'EOF'
[Greeter]
background=/usr/share/backgrounds/arch-mini/login.jpg
background-color=#1c1c1c
draw-user-backgrounds=false
content-align=center
show-hostname=true
theme-name=Mint-Y-Dark
icon-theme-name=Mint-Y
font-name=Noto Sans CJK SC 11
EOF

# 在已运行的磁盘系统上立即生效；chroot 内不要执行 restart
sudo systemctl restart lightdm.service
```

---

## 5. 壁纸与主题一键同步（用户设置什么，登录界面就什么）

slick-greeter 不会自动跟随用户的 GTK 主题；用户壁纸虽然可通过 AccountsService 联动（`draw-user-backgrounds=true`），但家目录权限和图片格式经常导致 greeter 读不到。最可靠的做法是**运行一次同步脚本**：读取当前用户正在用的壁纸、GTK 主题、图标主题与字体，复制到全局可读位置后写入 `/etc/lightdm/slick-greeter.conf`。

**用法**：在桌面终端里把下面整段保存为 `~/.local/bin/sync-login-theme`（或直接 `bash` 运行），以后每次换了壁纸/主题再跑一次即可；脚本幂等，需要 `sudo`（`wheel` 组用户可正常提权）。

```bash
#!/usr/bin/env bash
# sync-login-theme.sh — 把当前用户的壁纸与主题同步到 LightDM slick-greeter
# 运行：bash sync-login-theme.sh（桌面终端），或保存为 ~/.local/bin/sync-login-theme 后 chmod +x
set -euo pipefail

# 0. 基础检查；指定用户 session bus，SSH 下也能读到真实桌面设置
[[ -d /etc/lightdm ]] || { echo "未检测到 LightDM，无需同步" >&2; exit 1; }
export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=/run/user/$(id -u)/bus}"

gs()   { gsettings get "$1" "$2" 2>/dev/null | tr -d "'" | sed 's/^@.*//'; }
first() { for v in "$@"; do [[ -n "$v" && "$v" != "None" ]] && { printf '%s\n' "$v"; return 0; }; done; }
ini_get() {
  awk -F= -v k="$1" '$1 ~ "^[[:space:]]*"k"[[:space:]]*$" {
    gsub(/^[[:space:]]+|[[:space:]]+$/, "", $2); print $2; exit
  }' "$HOME/.config/gtk-3.0/settings.ini" 2>/dev/null || true
}

# 1. 读取当前用户壁纸（Cinnamon → GNOME → XFCE）
URI="$(first \
  "$(gs org.cinnamon.desktop.background picture-uri)" \
  "$(gs org.gnome.desktop.background picture-uri)")"
if [[ -z "$URI" ]] && command -v xfconf-query >/dev/null 2>&1; then
  URI="$(xfconf-query -c xfce4-desktop -p /backdrop/screen0/monitor0/workspace0/last-image 2>/dev/null || true)"
fi
[[ -n "$URI" ]] || { echo "未读到壁纸设置，请先在桌面里设置一次壁纸" >&2; exit 1; }

WALLPAPER="$(python3 -c 'import sys, urllib.parse; u = sys.argv[1]; \
  print(urllib.parse.unquote(urllib.parse.urlparse(u).path if u.startswith("file://") else u))' "$URI")"
[[ -f "$WALLPAPER" ]] || { echo "壁纸文件不存在：$WALLPAPER" >&2; exit 1; }

# 2. 读取当前用户的 GTK 主题 / 图标主题 / 字体（Cinnamon → GNOME → gtk-3.0/settings.ini）
GTK_THEME="$(first "$(gs org.cinnamon.desktop.interface gtk-theme)" \
                   "$(gs org.gnome.desktop.interface gtk-theme)" "$(ini_get gtk-theme-name)")"
ICON_THEME="$(first "$(gs org.cinnamon.desktop.interface icon-theme)" \
                    "$(gs org.gnome.desktop.interface icon-theme)" "$(ini_get icon-theme-name)")"
FONT_NAME="$(first "$(gs org.cinnamon.desktop.interface font-name)" \
                   "$(gs org.gnome.desktop.interface font-name)" "$(ini_get font-name)")"

# 3. 确保 greeter 已安装，并按 xgreeters 实际文件名确定会话名
pacman -Q lightdm-slick-greeter >/dev/null 2>&1 || sudo pacman -S --noconfirm lightdm-slick-greeter
SESSION="$(find /usr/share/xgreeters -maxdepth 1 -name '*slick*greeter*.desktop' \
            -printf '%f\n' 2>/dev/null | head -1 | sed 's/\.desktop$//')"
[[ -n "$SESSION" ]] || { echo "未在 /usr/share/xgreeters/ 找到 slick-greeter 会话文件" >&2; exit 1; }

# 4. 把用户私有主题/图标复制到全局目录（greeter 以 lightdm 用户运行，读不到 ~/.themes）
ensure_asset() {  # <sysdir> <name> <homedir...>
  local sysdir="$1" name="$2"; shift 2
  [[ -n "$name" ]] || return 0
  [[ -d "$sysdir/$name" ]] && return 0
  local src
  for src in "$@"; do
    if [[ -d "$src/$name" ]]; then
      sudo mkdir -p "$sysdir"
      sudo cp -a "$src/$name" "$sysdir/$name"
      echo "已复制主题 $name → $sysdir/"
      return 0
    fi
  done
  echo "警告：$sysdir 下找不到 '$name'，将跳过该项（保留原配置）" >&2
  return 1
}
ensure_asset /usr/share/themes "$GTK_THEME" "$HOME/.themes" "$HOME/.local/share/themes" || GTK_THEME=""
ensure_asset /usr/share/icons  "$ICON_THEME" "$HOME/.icons" "$HOME/.local/share/icons"  || ICON_THEME=""

ext="${WALLPAPER##*.}"
[[ "$ext" =~ ^[A-Za-z0-9]{2,5}$ ]] || ext=jpg
DEST="/usr/share/backgrounds/arch-mini/login.$ext"
sudo install -d -m 755 /usr/share/backgrounds/arch-mini
sudo install -m 644 "$WALLPAPER" "$DEST"

# 5. 写入配置：只更新壁纸/主题相关键，保留 content-align、show-hostname 等其他自定义项
sudo install -d -m 755 /etc/lightdm/lightdm.conf.d
printf '[Seat:*]\ngreeter-session=%s\n' "$SESSION" | \
  sudo tee /etc/lightdm/lightdm.conf.d/99-greeter.conf >/dev/null

sudo python3 - "$DEST" "${GTK_THEME:-}" "${ICON_THEME:-}" "${FONT_NAME:-}" <<'PY'
import configparser, os, sys
path = "/etc/lightdm/slick-greeter.conf"
cp = configparser.ConfigParser(interpolation=None, strict=False)
cp.optionxform = str.lower
if os.path.exists(path):
    cp.read(path)
if not cp.has_section("Greeter"):
    cp.add_section("Greeter")
vals = {
    "background": sys.argv[1],
    "background-color": "#1c1c1c",
    "draw-user-backgrounds": "false",
    "content-align": "center",
}
for key, val in (("theme-name", sys.argv[2]),
                 ("icon-theme-name", sys.argv[3]),
                 ("font-name", sys.argv[4])):
    if val:
        vals[key] = val
for key, val in vals.items():
    cp.set("Greeter", key, val)
with open(path, "w") as f:
    cp.write(f)
PY

echo "已同步：壁纸=$DEST"
echo "        主题=${GTK_THEME:-<未变>}  图标=${ICON_THEME:-<未变>}  字体=${FONT_NAME:-<未变>}"
echo "注销或重启后生效（也可手动：sudo systemctl restart lightdm.service）"
```

**脚本行为与边界**

| 项目 | 说明 |
| --- | --- |
| 壁纸来源 | 依次读 `org.cinnamon.desktop.background picture-uri` → `org.gnome.desktop.background picture-uri` → XFCE `xfconf-query`；自动解码 `file://` URI（含中文/空格路径），复制到 `/usr/share/backgrounds/arch-mini/login.<ext>` 并设 `644` |
| 主题来源 | 依次读 `org.cinnamon.desktop.interface` → `org.gnome.desktop.interface` → `~/.config/gtk-3.0/settings.ini` 的 `gtk-theme-name` / `icon-theme-name` / `font-name` |
| Cinnamon 主题 vs GTK 主题 | 登录界面是 GTK3 程序，只认 GTK 主题（`theme-name`），不是 `org.cinnamon.theme name`（那个管面板和桌面外壳）；多数 Cinnamon 主题包自带同名 `gtk-3.0` 目录，因此能保持一致 |
| 私有主题 | `~/.themes`、`~/.local/share/themes`、`~/.icons`、`~/.local/share/icons` 里的主题会自动复制到 `/usr/share/themes`、`/usr/share/icons`，否则 `lightdm` 用户无权读取 |
| 图片格式 | `slick-greeter` 用 `Gdk.Pixbuf.from_file()` 按内容识别图片；若壁纸是 `.jxl`/`.avif` 等且登录界面背景黑掉，装 `gdk-pixbuf2-jxl` 等加载器或把壁纸转成 jpg/png 后重跑脚本 |
| 配置安全 | 用 Python `configparser` 只改指定键并去重，不会破坏 `content-align`、`show-hostname` 等已有设置，重复运行幂等；改完需注销/重启才生效（不会擅自踢掉当前图形会话） |

**给桌面加一个"同步登录界面"启动器（可选）**

把上面的脚本保存为 `~/.local/bin/sync-login-theme` 并 `chmod +x`，再建一个桌面入口，以后换完壁纸/主题点一下、输入自己的密码即可同步：

```bash
mkdir -p ~/.local/bin ~/.local/share/applications
# 用编辑器把上面的脚本内容写入 ~/.local/bin/sync-login-theme
chmod +x ~/.local/bin/sync-login-theme

cat > ~/.local/share/applications/sync-login-theme.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=Sync Login Screen
Comment=Apply current wallpaper and theme to the login screen
Exec=/usr/bin/env bash %h/.local/bin/sync-login-theme
Terminal=true
Categories=Settings;
EOF
```

> 关于"完全自动跟随"：写 `/etc/lightdm/` 需要 root，若用 systemd user path 监控 `~/.config/dconf/user` 静默触发，就必须配置免密 sudoers。**不要**为 `/usr/bin/python3`、`/usr/bin/cp` 等通用命令开放免密 root（等同直接给出 root 权限）；面向多用户的发行版建议保持手动触发，或仅精确授权一个只接受固定参数、不执行任意代码的专用 root helper。

---

## 6. 固化进 arch-mini ISO（让安装后的系统自带此样式）

Live ISO 使用 `liveuser` 自动登录，看不到 greeter；但把包与配置装进 rootfs 后，**经由 Calamares 装出的磁盘系统**会自动呈现 Mint 风格登录界面。

1. **包清单**：在 `profiles/archlinux/packages.x86_64` 与 `profiles/manjaro/packages.x86_64` 中加入 `lightdm-slick-greeter`、`mint-themes`、`mint-y-icons`（离线安装能直接用，无需联网）；壁纸也可放一份到 rootfs 的 `/usr/share/backgrounds/arch-mini/`。
2. **配置**：在 chroot 内按第 4 节执行（**不要**执行最后的 `systemctl restart lightdm.service`），把 `99-greeter.conf`、`slick-greeter.conf` 与壁纸写入 rootfs。
3. **与 Calamares 收尾的关系**：`calamares/scripts/calamares-final` 只删除 `/etc/lightdm/lightdm.conf.d/99-autologin.conf`（关闭 liveuser 自动登录）并写入目标用户的自动登录配置，不触碰 `99-greeter.conf` 与 `slick-greeter.conf`，因此 Mint 风格登录界面会被保留。
4. **打包**：`make iso` 后用 ISO 启动 → 自动进 Live 桌面 → 运行 Calamares 装盘 → 重启拔盘，即可在磁盘系统看到全屏壁纸 + 半透明登录卡片。

> 若希望**刚装完不自动登录、直接显示登录界面**，可在 `calamares-final` 步骤 6 中去掉写 `99-autologin.conf` 的那段（只保留删 liveuser 自动登录），这样重启即停在 slick-greeter。

---

## 7. 排查清单

| 现象                            | 原因与处理                                                                                                                                                                                                                                                     |
| ----------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 重启后仍是黑底白框                     | `greeter-session` 未生效：检查 `/etc/lightdm/lightdm.conf.d/99-greeter.conf` 的值是否与 `/usr/share/xgreeters/*.desktop` 文件名一致；确认 `pacman -Q lightdm-slick-greeter` 已安装；看 `/var/log/lightdm/seat0-greeter.log`                                                       |
| 背景全黑                          | `background` 路径不存在或权限不足：`ls -l` 确认 644；`draw-user-backgrounds=false`；图片格式用 jpg/png；`background` 不要写目录                                                                                                                                                     |
| 写了 `background-fit=cover` 不生效 | 该键属于 `lightdm-gtk-greeter`，slick-greeter 没有此键，背景固定按 cover 居中裁切铺满；多屏行为由 `stretch-background-across-monitors` 控制                                                                                                                                            |
| 登录卡片不透明 / 位置偏左                | 半透明由 slick-greeter 源码硬编码，与主题无关；若卡片偏左，设 `content-align=center`；`theme-name` 只影响控件配色，建议 `Mint-Y-Dark`                                                                                                                                                       |
| 中文显示方块                        | `font-name` 指定含 CJK 的字体（如 `Noto Sans CJK SC`），或安装 `noto-fonts-cjk`                                                                                                                                                                                        |
| greeter 秒退 / 登录循环             | 检查 `/var/log/lightdm/seat0-greeter.log` 与 `systemctl status lightdm.service`；X11/VBox 下若异常，可先确认 `/var/lib/lightdm`、`/var/lib/lightdm-data`、`/var/cache/lightdm` 已存在（见 `cinnamon-installation.zh-CN.md` 坑 1）；也可用 `slick-greeter --test-mode` 在当前 X 会话中单独预览 |
| 想图形化调整                        | 运行 `lightdm-settings`（需 `lightdm-settings` 包与 polkit），可直接选背景、主题、缩放、显示主机名与电源按钮                                                                                                                                                                             |

---

## 8. 源码依据（slick-greeter 2.2.15）

假设你的本地克隆路径为 `D:\GitHub\slick-greeter`（tag `2.2.15`，与远程 Manjaro 包同版本；路径请按实际替换）：

| 文件                                                          | 关键结论                                                                                                    |
| ----------------------------------------------------------- | ------------------------------------------------------------------------------------------------------- |
| `README.md`                                                 | `/etc/lightdm/slick-greeter.conf` 的 `[Greeter]` 段覆盖 dconf schema `x.dm.slick-greeter`；完整键位表             |
| `src/settings.vala`                                         | `apply_conf_settings()` 逐一读取 conf 键；**不存在 `background-fit`**，未知键会被忽略                                    |
| `data/x.dm.slick-greeter.gschema.xml`                       | 所有键的类型与默认值（`content-align` 默认 `left`、`draw-user-backgrounds` 默认 `true`、`background-color` 默认 `#000000`） |
| `src/background.vala`                                       | `BackgroundLoader.load()` 支持颜色或单文件；`scale()` 固定 cover 裁切；`draw-user-backgrounds` 优先于 `background`       |
| `src/dash-box.vala`                                         | `rgba(0.1, 0.1, 0.1, 0.55)` 圆角半透明面板 + 模糊背景，半透明效果不依赖 GTK 主题                                              |
| `src/main-window.vala`                                      | `content-align` 控制登录框 `START`/`CENTER`/`END` 对齐；`background-color` 设为 `#main-window` CSS 背景             |
| `debian/90-slick-greeter.conf`、`data/slick-greeter.desktop` | 上游/Debian 会话名为 `slick-greeter`；发行版打包可能改名为 `lightdm-slick-greeter`，须以 `/usr/share/xgreeters/` 实际文件为准     |
| `data/slick-greeter.8`                                      | `--test-mode` 可在当前 X 会话中测试 greeter，不必重启 LightDM                                                         |
