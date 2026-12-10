@echo off
chcp 65001 >nul
echo 正在启动 Clash Verge Rev 本地配置生成器...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0render-clash-config.ps1"
if errorlevel 1 (
    echo [ERROR] 执行失败，请查看上方报错信息。
    pause
)
