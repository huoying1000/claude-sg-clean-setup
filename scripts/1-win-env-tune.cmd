@echo off
chcp 65001 >nul
echo 正在启动 Windows 11 环境调优向导（新加坡时区 + 全局关闭 IPv6）...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0win-env-tune.ps1"
if errorlevel 1 (
    echo [ERROR] 执行失败，请查看上方报错信息。
    pause
)
