# 通过 SSH 调试 VirtualBox 虚拟机并从 Windows 同步工程

本文记录一套实际用过的开发工作流：用 `qemu-nbd` 在 Linux 宿主上把 VDI 做成可启动系统，挂回 VirtualBox 后，通过 SSH 从 Windows 宿主操作虚拟机、并用 `scp` 同步工程目录继续 `make` 构建。适用于"键盘输入不便、想直接粘贴命令和复制文本输出"的场景。

> 说明：端口转发只把 Windows 宿主的 `127.0.0.1:2222` 转到虚拟机，外部（包括 AI 助手所在的独立环境）访问不到你本机的 `127.0.0.1`。这套配置解决的是**你自己**从 Windows 操作虚拟机，不是让外部连进来。

## 1. 虚拟机内安装并启动 sshd

Arch 的包名是 `openssh`，服务名是 `sshd`：

```bash
pacman -S openssh
passwd root                                   # root 默认空密码，SSH 不接受空密码登录，先设一个
sed -i 's/^#\?PermitRootLogin.*/PermitRootLogin yes/' /etc/ssh/sshd_config
systemctl enable --now sshd
systemctl is-active sshd                      # 应输出 active
ip addr show                                  # NAT 模式通常是 10.0.2.15
```

**输入法坑**：上面 `sed` 那条含单引号，中文输入法可能把直引号 `'` 转成弯引号，导致 bash 停在 `>` 续行提示符等你补引号。此时按 **Ctrl+C** 脱困，改用无引号写法：

```bash
echo PermitRootLogin yes >> /etc/ssh/sshd_config
grep PermitRootLogin /etc/ssh/sshd_config
systemctl restart sshd
```

Arch 默认配置里 `PermitRootLogin` 那行是被注释的（`#PermitRootLogin prohibit-password`），所以追加的新行会生效。若 `grep` 显示还有一条未注释的 `prohibit-password`（sshd 取第一个生效值），用无引号 `sed` 改：

```bash
sed -i s/^PermitRootLogin.*/PermitRootLogin\ yes/ /etc/ssh/sshd_config
```

## 2. VirtualBox 端口转发设置

**图形界面**：虚拟机 → 设置 → 网络 → 网卡 1 → 端口转发 → 新增规则：

| 字段 | 值 |
|---|---|
| 名称 | `ssh` |
| 协议 | TCP |
| 主机 IP | `127.0.0.1` |
| 主机端口 | `2222` |
| 子系统 IP | `10.0.2.15`（留空也行） |
| 子系统端口 | `22` |

**命令行**（Windows 宿主的 PowerShell / CMD，把 `VM名称` 换成实际名字）：

```powershell
VBoxManage modifyvm "VM名称" --natpf1 "ssh,tcp,127.0.0.1,2222,,22"
VBoxManage showvminfo "VM名称" | findstr NAT        # 查看现有规则
VBoxManage modifyvm "VM名称" --natpf1 delete "ssh"  # 删除规则
```

从 Windows 连接：

```powershell
ssh -p 2222 root@127.0.0.1
```

首次连接输入 `yes` 接受指纹，再输 root 密码即可。

## 3. 从 Windows 同步工程到虚拟机

scp 是字节级复制，源目录里的 LF 行尾会原样带过去，不会重新引入 CRLF。但 Windows 侧要确认工程目录里没有 `new_building_os/` 等旧构建产物（见第 4 节）。

### 3.1 推送

注意 scp 的端口参数是**大写 `-P`**（ssh 是小写 `-p`），且 NAT 场景下连 `127.0.0.1:2222` 而不是 `10.0.2.15`（除非另配了 host-only 网卡能直连）：

```powershell
scp -P 2222 -r "D:/GitHub/arch-mini" root@127.0.0.1:/mnt/D/
```

### 3.2 复制后的收尾（在虚拟机里，以 root 通过 SSH 执行）

```bash
# 1. 先看清楚目标目录，确认 /mnt/D 不是映射回 Windows 的共享文件夹
ls -ld /mnt/D /mnt/D/arch-mini

# 2. scp 以 root 写入，文件属主是 root；若继续用普通用户（如 a）构建，要改属主
chown -R a:a /mnt/D/arch-mini

# 3. 验证行尾：看到 b a s e \n（无 \r）即正确
od -c /mnt/D/arch-mini/profiles/archlinux/packages.x86_64 | head -2
```

然后切到普通用户重新构建：

```bash
su - a
cd /mnt/D/arch-mini
make clean && make
```

## 4. 从虚拟机取回 ISO 和产物

构建产物在虚拟机的 `/mnt/D/arch-mini/dist/`。注意 `/mnt/D` 是**虚拟机内部的挂载点**，未必映射回 Windows 的 D 盘——先按 3.2 节的 `ls -ld /mnt/D` 确认；若确实不是共享文件夹，就必须通过 scp 取回，Windows 侧直接访问不到。

在 **Windows PowerShell** 里执行（端口大写 `-P`，连接 `127.0.0.1:2222`；用户名换成你 SSH 登录时用的，如 `a` 或 `root`）：

```powershell
# 拉 ISO（文件名含版本/时间戳，会随构建变化；用通配符最省事）
scp -P 2222 a@127.0.0.1:/mnt/D/arch-mini/dist/arch-base-*.iso C:\Users\may\Desktop\

# 连同校验文件一起拉
scp -P 2222 a@127.0.0.1:/mnt/D/arch-mini/dist/arch-base-*.iso* C:\Users\may\Desktop\
```

在 Windows 侧校验传输完整性（把文件名换成实际拉到的）：

```powershell
cd C:\Users\may\Desktop
certutil -hashfile arch-base-1.0.0-2612131425-x86_64.iso SHA256
```

把输出的哈希与 `.sha256` 文件里的值对一下，一致即完整。scp 不支持断点续传，中途断了就整条命令重跑（ISO 约 264 MB）。

> 反向取回其它产物（日志、VDI 等）同理：把源路径换成虚拟机里的绝对路径即可；VDI 较大，走共享文件夹或虚拟介质通常比 scp 更快。

## 5. 同步时的四个坑

1. **地址/端口**：按端口转发配置，Windows 侧应连 `root@127.0.0.1 -p 2222`；`10.0.2.15` 是 NAT 内虚拟机地址，宿主通常直连不到。scp 端口用大写 `-P`。
2. **文件属主**：scp 以 root 写入后属主是 root，普通用户执行 `make fix-perms` 里的 `sed -i` 会因权限失败，需先 `chown -R a:a`。或者干脆用 root 直接 `bash build.sh`（`build.sh` 的 `need_sudo()` 在 uid=0 时把 `SUDO` 置空，支持 root 构建，只有 makefile 的 `bootstrap` 目标拒绝 root）。
3. **旧构建产物不会被删**：scp 只覆盖同名文件，不会删除目标里多余的目录。上次失败留下的 `new_building_os/` 仍在，所以复制后必须 `make clean && make`，确保按新包清单和 mods 重建。
4. **`scp -r` 嵌套**：若 `/mnt/D/arch-mini` 已存在，某些 scp 实现会复制成 `/mnt/D/arch-mini/arch-mini`。稳妥做法是推送前先删旧目录——**前提是 `/mnt/D` 不是映射回 Windows 的共享文件夹**，否则 `rm -rf` 会删掉 Windows 上的源工程。稳妥流程：

   ```powershell
   ssh -p 2222 root@127.0.0.1 "ls -ld /mnt/D /mnt/D/arch-mini"
   # 确认不是共享后：
   ssh -p 2222 root@127.0.0.1 "rm -rf /mnt/D/arch-mini"
   scp -P 2222 -r "D:/GitHub/arch-mini" root@127.0.0.1:/mnt/D/
   ssh -p 2222 root@127.0.0.1 "chown -R a:a /mnt/D/arch-mini"
   ```

## 6. 相关文档

- 装桌面、LightDM 排障、固化进 ISO：[xfce-installation.zh-CN.md](xfce-installation.zh-CN.md)
- 构建与安装的踩坑总集（含缓存被误删、签名超时重试）：[PITFALLS.zh-CN.md](PITFALLS.zh-CN.md)
- 用 nbd 制作并装到 VDI 的脚本：`test/install-iso-to-disk.sh`
