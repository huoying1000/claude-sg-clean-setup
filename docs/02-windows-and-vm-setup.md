# 02. 本机与虚拟机环境调优（双路线）

在配置网络之前，先根据你的日常使用习惯选择一条路线，把本地系统时区、IPv6 与浏览器环境调优到位。

---

## 如何选择路线？

- **路线 A（Windows 11 真机轻量化，推荐大多数人）**：适合需要在日常真机上直接配合本地代码目录、Codex / Antigravity / Orca 等多工具联动的用户。配置轻量，CleanIP 实测可达 **95~96 分（0 异常）**。
- **路线 B（VMware 英文 Windows 11 安全屋）**：适合追求极致环境隔离、希望彻底消除中文系统字体与本机指纹的用户（建议宿主机 ≥ 16GB 内存、D 盘预留 60GB+ 空间）。

---

## 路线 A：Windows 11 真机调优

### 1. 一键调优时区与全局禁用 IPv6（双击即可）

- **新手推荐方式**：直接双击 [`scripts/1-win-env-tune.cmd`](../scripts/1-win-env-tune.cmd)，在弹出的管理员 UAC 提示中点 **「是」** 即可自动完成。
- **命令行方式**（会自动触发 UAC 提权）：
  ```powershell
  powershell -ExecutionPolicy Bypass -File .\scripts\win-env-tune.ps1
  ```

脚本会自动完成以下两项操作（修改前自动备份原值到 `scripts/win-env-backup.local.json`，随时可运行 `win-env-tune.ps1 -Restore` 一键还原）：
1. **切换系统时区为新加坡**：`tzutil /s "Singapore Standard Time"`
   - 新加坡与北京时间同为 `UTC+8`，可消除 CleanIP 时区不匹配扣分。
2. **注册表全局关闭 IPv6**：
   - 向 `HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters` 写入 `DisabledComponents = 255`（DWORD）。
   - 微软官方一般不建议全局禁用 IPv6；本方案仅在需要避免虚拟网卡/IPv6 泄漏时使用，若不想改动可加 `-SkipIpv6` 参数跳过。

> **重要**：若改动了 IPv6 设置，请保存好打开的文档后手动**重启电脑**使其生效。

### 2. 创建英文 Chrome 专属分身（不影响日常逛中文网页）

建议为 Claude 单独建一个 Chrome 用户分身，与日常中文浏览完全隔离：

1. 点击 Chrome 右上角头像 → **添加（Add）** → 创建一个专用分身（例如 `Claude-SG`）。
2. 在该分身中打开 `chrome://settings/languages`：
   - 添加 `English (United States)` 或 `English (Singapore)` 并**置顶**；
   - **彻底移除** `Chinese (Simplified)` / `zh-CN`（未移除会被 CleanIP 扣 22 分）。
3. 安装扩展 **WebRTC Control**，并按以下正确方式开启（**若此时你电脑还没有临时梯子打不开 Chrome 商店，先跳过这一步，等第 3、4 步把 Clash 跑通后再回来装**）：
   - 点击 Chrome 右上角 **拼图图标（扩展程序）** → 把 `WebRTC Control` **固定（Pin）到工具栏** → **左键点击工具栏上的插件图标使其点亮变蓝**（不要点进扩展的“网站权限设置页”，那里没有开关）。
4. 打开 `chrome://settings/system`，关闭 **“关闭 Google Chrome 后继续运行后台应用”**（避免关闭窗口后进程残留导致切节点不生效）。
5. （可选）打开 `chrome://flags`，搜索 `Experimental QUIC protocol` 并设为 **Disabled**（避免部分环境下 QUIC/UDP 导致 Google 或代理偶发异常）。

> **多开窗口安全吗？**
> 安全！在**同一个英文专属分身**里随便多开标签页或按 `Ctrl+N` 多开浏览器窗口都没有问题；只要绝对不要在日常中文主力分身里登录 Claude 即可。

---

## 路线 B：VMware 英文 Windows 11 安全屋

如果你希望彻底隔离系统字体与本机环境，可在 VMware Workstation 中安装纯英文版 Windows 11（建议从官网手动下载安装包，并在微软官网直接下载原版英文 Win 11 ISO，不要用速度很慢的媒体创建工具）。

### 1. 虚拟机基础配置建议
- **安装目录与虚拟机目录必须分开**：切勿把 VMware 软件本体和虚拟机 `.vmx` 文件放在同一个文件夹（否则容易报 `Unable to find the VMX binary 'vmware-vmx.exe'`）；可将虚拟机单独存放在 `D:\VMs\Win11-SG` 防爆 C 盘。
- **Clash 装在哪里？**：**强烈建议直接把 Clash Verge Rev 装在虚拟机内部并开启独立 TUN**，同时在虚拟机内同样运行 `1-win-env-tune.cmd` 关闭 IPv6 并安装英文 Chrome + `WebRTC Control`，隔离最彻底、不干扰宿主机网络。
- **显示设置**：勾选 **加速 3D 图形（Accelerate 3D graphics）**，提升浏览器渲染流畅度。
- **VMware Tools**：系统装好后第一时间安装 VMware Tools，并在虚拟机选项中开启 **客户机与宿主机时间同步**（内部时区设为 `Singapore Standard Time`）；装好后即可直接从宿主机拖拽安装包或复制粘贴。

<details>
<summary><strong>点击展开：VMware 装机常见卡点速查（抢按启动键 / 绕过 TPM / 绕过微软账号 / 英文系统打中文）</strong></summary>

1. **开机抢不到 2 秒的 `Press any key to boot from CD/DVD`**：
   - 点开机后立刻用鼠标左键点一下黑屏内部，连续轻按空格键即可进入安装界面；否则会掉回蓝色 Boot Manager / `EFI Network Time out`。
2. **底部一直挂着黄条提示“未安装 Win 11 x64”**：
   - 属于 VMware 正常提示，直接忽略即可，不影响安装。
3. **提示“这台电脑无法运行 Windows 11”（TPM / Secure Boot / 内存检查）**：
   - 在报错界面按 `Shift + F10` 打开命令提示符，输入 `regedit` 回车；
   - 定位到 `HKEY_LOCAL_MACHINE\SYSTEM\Setup`，右键新建项 **`LabConfig`**；
   - 在 `LabConfig` 下新建 3 个 `DWORD (32 位)` 值并均设为 `1`：`BypassTPMCheck`、`BypassSecureBootCheck`、`BypassRAMCheck`；
   - 关闭窗口，点左上角返回再点下一步即可继续。
4. **OOBE 阶段强制要求登录微软账号**：
   - 先断开虚拟机网络连接（VMware 右下角网卡图标 → 断开连接）；
   - 按 `Shift + F10`（部分笔记本需 `Fn + Shift + F10`，或点右下角辅助功能打开屏幕键盘）打开命令提示符，输入 `OOBE\BYPASSNRO` 回车；
   - 自动重启后选择 **“我没有 Internet 连接” → “继续执行受限设置”** 创建离线本地账户。
5. **纯英文系统怎么用中文和 Claude 对话？**
   - 在 `Settings → Time & language → Language & region` 中仅添加中文输入法（Microsoft Pinyin），**绝对不要修改 Windows Display language（保持 English）**；或者直接在宿主机打字复制粘贴进虚拟机。

</details>

---

## 下一步

确认系统时区已是新加坡并已重启电脑后，进入 [03. 新加坡中转 VPS 与 sing-box 部署](03-vps-singbox-deploy.md)。
