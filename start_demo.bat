@echo off
chcp 65001 >nul
rem 一键演示启动：先起智能服务（mock 模式无需任何 key），再开客户端
rem 用法：双击本文件，或命令行 start_demo.bat [Godot_exe路径]
rem 注意：本文件必须保持 CRLF 行尾（LF 会导致 cmd 解析异常秒退）
setlocal
cd /d "%~dp0"

set GODOT_EXE=%~1
if "%GODOT_EXE%"=="" set "GODOT_EXE=C:\Users\flyn4\Desktop\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe"
if not exist "%GODOT_EXE%" (
    echo [!] 未找到 Godot: %GODOT_EXE%
    echo     用法: start_demo.bat "你的Godot.exe完整路径"
    pause
    exit /b 1
)

rem 0) 端口预检：残留旧 server 会让新代码测试打到旧进程（项目教训）
for /f "tokens=5" %%p in ('netstat -ano ^| findstr ":8765" ^| findstr "LISTENING"') do (
    echo [!] 端口 8765 被占用 PID=%%p，清理残留进程...
    taskkill /F /PID %%p >nul 2>&1
)
ping -n 2 127.0.0.1 >nul

rem 1) 启动智能服务（日志落 server\server.log，窗口最小化）
echo [1/2] 启动智能服务 server\ws_server.py（mock 模式）...
start "travel_game server" /min cmd /c "cd server && python -u ws_server.py > server.log 2>&1"

rem 2) 等待服务就绪（最多 10 秒），失败时展示日志并停住窗口
set /a tries=0
:wait_port
set /a tries+=1
netstat -ano | findstr ":8765" | findstr "LISTENING" >nul
if errorlevel 1 (
    if %tries% geq 10 (
        echo [!] 服务启动失败，最近日志如下（server\server.log）：
        type server\server.log 2>nul
        echo.
        pause
        exit /b 1
    )
    ping -n 2 127.0.0.1 >nul
    goto wait_port
)
echo      服务已就绪 ws://127.0.0.1:8765

rem 3) 启动客户端（主菜单选景点开始体验）
echo [2/2] 启动客户端...
"%GODOT_EXE%" --path client-godot --resolution 1280x720
endlocal
