@echo off
chcp 65001 >nul
echo [步骤 1/2] 安装/刷新 Claude Desktop 双栈防火墙出站隔离规则（将弹出管理员 UAC 确认）...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0claude-desktop-firewall.ps1" -Action Install -NoPause
if errorlevel 1 (
    echo [ERROR] 防火墙规则安装失败（可能未找到 Claude.exe 或取消了 UAC），已中止步骤 2。
    pause
    exit /b 1
)
echo.
echo [步骤 2/2] 创建桌面「Claude (SG Guarded)」无黑框快捷方式...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0launch-claude-guarded.ps1" -InstallShortcut
if errorlevel 1 (
    echo [ERROR] 桌面快捷方式创建失败，请查看上方报错信息。
    pause
    exit /b 1
)
pause
