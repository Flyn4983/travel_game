@echo off
rem 一键演示启动：先起智能服务（mock 模式无需任何 key），再开客户端
rem 用法：双击本文件，或命令行 start_demo.bat [Godot_exe路径]
rem 说明：默认假设 Godot 便携版解压在 C:\Users\flyn4\Desktop\Godot_v4.7.2-stable_win64.exe\
setlocal
cd /d "%~dp0"

set GODOT_EXE=%~1
if "%GODOT_EXE%"=="" set "GODOT_EXE=C:\Users\flyn4\Desktop\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe"
if not exist "%GODOT_EXE%" (
    echo [!] 未找到 Godot: %GODOT_EXE%
    echo     用法: start_demo.bat "你的Godot.exe完整路径"
    pause & exit /b 1
)

rem 0) 端口预检：残留旧 server 会让新代码测试打到旧进程（项目教训）
netstat -ano | findstr ":8765" | findstr "LISTENING" >nul && (
    echo [!] 端口 8765 已被占用，尝试按 PID 清理残留进程…
    for /f "tokens=5" %%p in ('netstat -ano ^| findstr ":8765" ^| findstr "LISTENING"') do taskkill /F /PID %%p >nul 2>&1
    timeout /t 1 >nul
)

rem 1) 启动智能服务
echo [1/2] 启动智能服务 server\ws_server.py（mock 模式）…
start "travel_game server" /min cmd /c "cd server && python ws_server.py"

rem 2) 启动客户端（主菜单选景点）
echo [2/2] 启动客户端（在主菜单选择景点开始体验）…
timeout /t 2 >nul
"%GODOT_EXE%" --path client-godot --resolution 1280x720

endlocal
