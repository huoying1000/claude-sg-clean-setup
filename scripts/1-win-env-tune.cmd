@echo off
chcp 65001 >nul
set "REGION=SG"
if not "%~1"=="" set "REGION=%~1"
echo 正在启动 Windows 11 环境调优向导（目标地区: %REGION% / 时区 + 全局关闭 IPv6）...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0win-env-tune.ps1" -Region "%REGION%"
if errorlevel 1 (
    echo [ERROR] 执行失败，请查看上方报错信息。
    pause
)
