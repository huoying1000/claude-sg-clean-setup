# 02. 本机与虚拟机环境调优（双路线）

在配置网络之前，先根据你的日常使用习惯选择一条路线，把本地系统时区、IPv6 与浏览器环境调优到位。

---

## 如何选择路线？

- **路线 A（Windows 11 真机轻量化）**：适合需要在日常真机上直接配合本地代码目录、Codex / Antigravity / Orca 等工具联动的用户。配置轻量，CleanIP 实测可达 **95~96 分（0 异常）**。
- **路线 B（VMware 英文 Windows 11 安全屋）**：适合追求极致环境隔离、希望彻底消除中文系统字体与本机指纹的用户。

---

## 路线 A：Windows 11 真机调优

### 1. 一键调优时区与全局禁用 IPv6（双击即可）

- **新手推荐方式**：直接双击 [`scripts/1-win-env-tune.cmd`](../scripts/1-win-env-tune.cmd)，在弹出的管理员 UAC 提示中点 **「是」** 即可自动完成。
- **命令行方式**（会自动触发 UAC 提权）：
  ```powershell
  powershell -ExecutionPolicy Bypass -File .\scripts\win-env-tune.ps1
  ```

脚本会自动完成以下两项操作：
1. **切换系统时区为新加坡**：`tzutil /s "Singapore Standard Time"`
   - 新加坡与北京时间同为 `UTC+8`，对日常使用零副作用，却能直接消除 CleanIP 时区不匹配的 30 分扣分。
2. **注册表全局关闭 IPv6**：
   - 向 `HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters` 写入 `DisabledComponents = 255`（DWORD）。
   - 之所以不推荐逐网卡执行 `Disable-NetAdapterBinding`，是因为安装了 Clash / VPN 虚拟网卡后该命令常报 `Error 126`。通过注册表全局禁用更彻底且无报错。

> **重要**：执行完毕后请**重启电脑**，让 IPv6 禁用彻底生效。

### 2. 创建英文 Chrome 专属分身

建议为 Claude 单独建一个 Chrome 用户分身，与日常中文浏览完全隔离：

1. 点击 Chrome 右上角头像 → **添加（Add）** → 创建一个专用分身（例如 `Claude-SG`）。
2. 在该分身中打开 `chrome://settings/languages`：
   - 添加 `English (United States)` 或 `English (Singapore)` 并**置顶**；
   - **移除** `Chinese (Simplified)` / `zh-CN`。
3. 安装扩展 **WebRTC Control**，并将其图标固定且**点亮开启**，防止 WebRTC 泄漏内网/真实 IP。
4. 打开 `chrome://settings/system`，关闭 **“关闭 Google Chrome 后继续运行后台应用”**（避免关闭窗口后进程残留导致切节点不生效）。
5. （可选）打开 `chrome://flags`，搜索 `Experimental QUIC protocol` 并设为 **Disabled**，避免部分环境下 UDP/QUIC 绕过或抖动。

---

## 路线 B：VMware 英文 Windows 11 安全屋

如果你希望彻底隔离系统字体与本机环境，可在 VMware Workstation 中安装纯英文版 Windows 11：

### 1. 虚拟机基础配置建议
- **存放路径**：务必把虚拟机目录放在 **D 盘或其他大容量数据盘**，防止快照和虚拟磁盘撑爆 C 盘。
- **显示设置**：勾选 **加速 3D 图形（Accelerate 3D graphics）**，提升浏览器渲染流畅度。
- **VMware Tools**：系统装好后第一时间安装 VMware Tools，并在虚拟机选项中开启 **客户机与宿主机时间同步**（宿主机或虚拟机内部均设为新加坡时区 `Singapore Standard Time`）。

### 2. 常见装机卡点绕过技巧

#### 卡点 1：提示“这台电脑无法运行 Windows 11”（TPM / Secure Boot / 内存检查）
1. 在报错界面按 `Shift + F10` 打开命令提示符，输入 `regedit` 回车。
2. 定位到 `HKEY_LOCAL_MACHINE\SYSTEM\Setup`，右键新建项 **`LabConfig`**。
3. 在 `LabConfig` 下新建 3 个 `DWORD (32 位)` 值，数值均设为 `1`：
   - `BypassTPMCheck` = `1`
   - `BypassSecureBootCheck` = `1`
   - `BypassRAMCheck` = `1`
4. 关闭注册表与命令行，点击左上角返回上一步再重新点击下一步即可继续安装。

#### 卡点 2：OOBE 阶段强制要求登录微软账号
1. 先断开虚拟机网络连接（VMware 右下角网卡图标 → 断开连接）。
2. 按 `Shift + F10` 打开命令提示符，输入：
   ```cmd
   OOBE\BYPASSNRO
   ```
3. 系统会自动重启，重启后选择 **“我没有 Internet 连接” → “继续执行受限设置”**，即可创建纯本地离线账户。

---

## 下一步

确认系统时区已是新加坡并已重启电脑后，进入 [03. 新加坡中转 VPS 与 sing-box 部署](03-vps-singbox-deploy.md)。
