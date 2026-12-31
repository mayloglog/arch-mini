# 通过 SSH 调试 VirtualBox 虚拟机并从 Windows 同步工程

本文记录一套实际用过的开发工作流：用 `qemu-nbd` 在 Linux 宿主上把 VDI 做成可启动系统，挂回 VirtualBox 后，通过 SSH 从 Windows 宿主操作虚拟机、并用 `scp` 同步工程目录继续 `make` 构建。适用于"键盘输入不便、想直接粘贴命令和复制文本输出"的场景。

> **脱敏约定**：下文示例统一按以下假设书写，请替换成你自己的实际环境：
> - 假设你的 Windows 工程目录为 `D:/GitHub/arch-mini`（Git Bash 中为 `/d/GitHub/arch-mini`），Windows 侧保存产物目录为 `<你的Windows保存目录>`
> - 假设你的路径为 `/mnt/D`（虚拟机内部的挂载目录，未必映射回 Windows 的 D 盘），虚拟机内工程目录为 `/mnt/D/arch-mini`
> - 假设你的 VirtualBox NAT 端口转发规则为宿主 `127.0.0.1:<主机端口>` → 客户机 `22`，SSH 登录用户为 `<用户名>`、密码为 `<密码>`
> - 命令中统一使用 `<主机端口>`、`<用户名>`、`<密码>`、`<你的工程目录>` 等占位符

> 说明：端口转发只把 Windows 宿主的 `127.0.0.1:<主机端口>` 转到虚拟机，外部访问不到你本机的 `127.0.0.1`。这套配置解决的是**你自己**从 Windows 操作虚拟机，不是让外部连进来。

## 1. 虚拟机内安装并启动 sshd

> 若使用本仓库生成的 Live ISO：当 `make customize` 的"自动安装 SSH"选 **y**（默认）时，`openssh` 已预装、`sshd` 已开机自启、root 密码为 `root`（由 `mods/02-ssh-mod` 在 `make` / `make chroot` 阶段配置，仅供本地调试，请按需修改），可直接 `ssh root@<虚拟机IP>` 登录，本节手动步骤可跳过。若当初选了 **n**，ISO 是纯控制台系统、无 sshd、root 空密码，需按下面步骤手动装 openssh。以下步骤仅针对"已经装好的磁盘系统"、自建 Live 环境，或选了 n 的本仓库 ISO。

Arch 的包名是 `openssh`，服务名是 `sshd`：

```bash
pacman -S openssh
passwd root                                   # 给 root 设密码（SSH 不接受空密码登录）；本仓库 ISO 默认已是 root/root，可改成自己的密码
# 下面两条故意不用引号：VBox 控制台逐字输入时，中文输入法容易把直引号转成弯引号。
# 先删掉所有 PermitRootLogin 行（含注释行），再追加唯一的生效行。
sed -i /PermitRootLogin/d /etc/ssh/sshd_config
echo PermitRootLogin yes >>/etc/ssh/sshd_config
systemctl enable --now sshd
systemctl is-active sshd                      # 应输出 active
sshd -T | grep -i permitrootlogin             # 必须显示 permitrootlogin yes
ip addr show                                  # 查看 NAT 内地址（通常为 10.0.2.x 网段）
```

**为什么不再用长 `sed`**：`sed -i 's/^#\?PermitRootLogin.*/PermitRootLogin yes/' /etc/ssh/sshd_config` 在 VBox 控制台很难逐字输对（`\?`、引号、大小写），中文输入法还会把 `'` 变成弯引号，导致 bash 停在 `>` 等你补引号（按 **Ctrl+C** 脱困）。上面的「删行 + 追加」两条都是无引号短命令，更稳。注意 OpenSSH 取**第一个**生效值，所以必须先删旧行再追加；只追加不删，可能被前面的行压过。

**生效值才是真值**：`sshd -T` 显示的是 sshd 实际采用的配置。现场 `passwd -S root` 为 `P`（密码已设）、`systemctl is-active sshd` 为 `active`，但 `sshd -T | grep pass` 仍是 `PermitRootLogin prohibit-password`，所以密码再对也登不上，Windows 端最后显示 `Permission denied (publickey).`。若执行上面两条后验证仍是 `prohibit-password`，用 `grep -r RootLogin /etc/ssh` 找 `/etc/ssh/sshd_config.d/*.conf` 里的覆盖项并同样删掉。

## 2. VirtualBox 端口转发设置

**图形界面**：虚拟机 → 设置 → 网络 → 网卡 1 → 端口转发 → 新增规则：

| 字段 | 值 |
|---|---|
| 名称 | `ssh` |
| 协议 | TCP |
| 主机 IP | `127.0.0.1` |
| 主机端口 | `<主机端口>`（示例常用 `2222`，请以 VBox 里实际填的值为准，不要照抄） |
| 子系统 IP | `10.0.2.15`（NAT 默认地址；留空也行） |
| 子系统端口 | `22` |

**命令行**（Windows 宿主的 PowerShell / CMD，把 `<VM名称>` 换成实际名字、`<主机端口>` 换成实际端口）：

```powershell
VBoxManage modifyvm "<VM名称>" --natpf1 "ssh,tcp,127.0.0.1,<主机端口>,,22"
VBoxManage showvminfo "<VM名称>" | findstr NAT        # 查看现有规则
VBoxManage modifyvm "<VM名称>" --natpf1 delete "ssh"  # 删除规则
```

从 Windows 连接：

```powershell
ssh -p <主机端口> <用户名>@127.0.0.1
```

首次连接输入 `yes` 接受指纹，再输 `<密码>` 即可。

### 2.1 登录失败快速判定（排障记录）

按这个顺序查，不要一上来就怀疑密码：

1. **端口**：以 VBox 转发规则为准。连到未配置的端口会落到别的 SSH 服务，报的还是「密码错误」。正确命令：`ssh -p <主机端口> <用户名>@127.0.0.1`。
2. **密码本身**：`passwd -S <用户名>` 应为 `P`；在控制台用 SSH 里输入的那个密码跑 `su - <用户名>`，能进去才说明密码一致。
3. **sshd 生效配置**：`sshd -T | grep -i permitrootlogin` 必须显示 `permitrootlogin yes`；`prohibit-password` 会直接拒绝 root 密码。改法见第 1 节的无引号短命令。
4. **认证日志**：失败一次后执行 `journalctl -u sshd -n 10`（进入分页按 `q` 退出）。`Failed password` 是密码/服务不对，`User <用户名> not allowed` 是配置问题，`invalid user` 是连错机器。
5. **host key 变化**：每次启动都会变（`mods/99-cleanup-mod` 删掉 host key 让 openssh 重新生成），不是故障，照常输 `yes` 接受。

## 3. 从 Windows 同步工程到虚拟机

scp 是字节级复制，源目录里的 LF 行尾会原样带过去，不会重新引入 CRLF。但 Windows 侧要确认工程目录里没有 `new_building_os/` 等旧构建产物（见第 4 节）。

### 3.1 推送

注意 scp 的端口参数是**大写 `-P`**（ssh 是小写 `-p`），且 NAT 场景下连 `127.0.0.1:<主机端口>` 而不是 `10.0.2.15`（除非另配了 host-only 网卡能直连）：

```powershell
scp -P <主机端口> -r "<你的工程目录>" <用户名>@127.0.0.1:/mnt/D/
```

### 3.2 复制后的收尾（在虚拟机里，以 root 通过 SSH 执行）

```bash
# 1. 先看清楚目标目录，确认 /mnt/D 不是映射回 Windows 的共享文件夹
ls -ld /mnt/D /mnt/D/arch-mini

# 2. scp 以 root 写入，文件属主是 root；若继续用普通用户（<用户名>）构建，要改属主
chown -R <用户名>:<用户名> /mnt/D/arch-mini

# 3. 验证行尾：看到 b a s e \n（无 \r）即正确
od -c /mnt/D/arch-mini/profiles/archlinux/packages.x86_64 | head -2
```

然后切到普通用户重新构建：

```bash
su - <用户名>
cd /mnt/D/arch-mini
make clean && make
```

## 4. 从虚拟机取回 ISO 和产物

构建产物在虚拟机的 `/mnt/D/arch-mini/dist/`。注意 `/mnt/D` 是**虚拟机内部的挂载点**，未必映射回 Windows 的 D 盘——先按 3.2 节的 `ls -ld /mnt/D` 确认；若确实不是共享文件夹，就必须通过 scp 取回，Windows 侧直接访问不到。

在 **Windows PowerShell** 里执行（端口大写 `-P`，连接 `127.0.0.1:<主机端口>`；用户名换成你 SSH 登录时用的，如 `<用户名>` 或 `root`）：

```powershell
# 拉 ISO（文件名含版本/时间戳，会随构建变化；用通配符最省事）
scp -P <主机端口> <用户名>@127.0.0.1:/mnt/D/arch-mini/dist/arch-base-*.iso "<你的Windows保存目录>\"

# 连同校验文件一起拉
scp -P <主机端口> <用户名>@127.0.0.1:/mnt/D/arch-mini/dist/arch-base-*.iso* "<你的Windows保存目录>\"
```

在 Windows 侧校验传输完整性（把文件名换成实际拉到的）：

```powershell
cd "<你的Windows保存目录>"
certutil -hashfile arch-base-1.0.0-2612131425-x86_64.iso SHA256
```

把输出的哈希与 `.sha256` 文件里的值对一下，一致即完整。scp 不支持断点续传，中途断了就整条命令重跑（ISO 约 264 MB）。

> 反向取回其它产物（日志、VDI 等）同理：把源路径换成虚拟机里的绝对路径即可；VDI 较大，走共享文件夹或虚拟介质通常比 scp 更快。

## 5. 同步时的四个坑

1. **地址/端口**：按端口转发配置，Windows 侧应连 `<用户名>@127.0.0.1 -p <主机端口>`；`10.0.2.15` 是 NAT 内虚拟机地址，宿主通常直连不到。scp 端口用大写 `-P`。
2. **文件属主**：scp 以 root 写入后属主是 root，普通用户执行 `make fix-perms` 里的 `sed -i` 会因权限失败，需先 `chown -R <用户名>:<用户名> /mnt/D/arch-mini`。或者干脆用 root 直接 `bash build.sh`（`build.sh` 的 `need_sudo()` 在 uid=0 时把 `SUDO` 置空，支持 root 构建，只有 makefile 的 `bootstrap` 目标拒绝 root）。
3. **旧构建产物不会被删**：scp 只覆盖同名文件，不会删除目标里多余的目录。上次失败留下的 `new_building_os/` 仍在，所以复制后必须 `make clean && make`，确保按新包清单和 mods 重建。
4. **`scp -r` 嵌套**：若 `/mnt/D/arch-mini` 已存在，某些 scp 实现会复制成 `/mnt/D/arch-mini/arch-mini`。稳妥做法是推送前先删旧目录——**前提是 `/mnt/D` 不是映射回 Windows 的共享文件夹**，否则 `rm -rf` 会删掉 Windows 上的源工程。稳妥流程：

   ```powershell
   ssh -p <主机端口> <用户名>@127.0.0.1 "ls -ld /mnt/D /mnt/D/arch-mini"
   # 确认不是共享后：
   ssh -p <主机端口> <用户名>@127.0.0.1 "rm -rf /mnt/D/arch-mini"
   scp -P <主机端口> -r "<你的工程目录>" <用户名>@127.0.0.1:/mnt/D/
   ssh -p <主机端口> <用户名>@127.0.0.1 "chown -R <用户名>:<用户名> /mnt/D/arch-mini"
   ```

## 6. 相关文档

- 装桌面、LightDM 排障、固化进 ISO：[xfce-installation.zh-CN.md](xfce-installation.zh-CN.md)
- 构建与安装的踩坑总集（含缓存被误删、签名超时重试）：[PITFALLS.zh-CN.md](PITFALLS.zh-CN.md)
- 用 nbd 制作并装到 VDI 的脚本：`test/install-iso-to-disk.sh`
