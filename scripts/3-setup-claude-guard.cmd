@echo off
chcp 65001 >nul
echo [步骤 1/2] 安装/刷新 Claude Desktop Windows 防火墙出站隔离规则（将弹出管理员 UAC 确认）...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0claude-desktop-firewall.ps1" -Action Install -NoPause
echo.
echo [步骤 2/2] 创建桌面「Claude (SG Guarded)」无黑框快捷方式...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0launch-claude-guarded.ps1" -InstallShortcut
pause
