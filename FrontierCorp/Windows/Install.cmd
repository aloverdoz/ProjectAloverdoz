@echo off
setlocal EnableExtensions
pushd "%~dp0" || exit /b 1
if exist FrontierCorp-Windows (
 echo Move the existing FrontierCorp-Windows folder before installing.
 pause
 exit /b 1
)
set "bundle=FrontierCorp-Windows-x64.zip"
if not exist "%bundle%" curl.exe -fL --retry 3 -o "%bundle%.part" "https://github.com/aloverdoz/ProjectAloverdoz/releases/download/frontier-ocean-4/FrontierCorp-Windows-x64.zip" || goto failed
if exist "%bundle%.part" move /y "%bundle%.part" "%bundle%" >nul || goto failed
certutil -hashfile "%bundle%" SHA256 | findstr /i 5ac7b2e4ac1e60cdf02a8c3c3005ee8bcef3fe6e34137a6ade806ab06a05eec5 >nul || goto failed
mkdir FrontierCorp-Windows || goto failed
tar.exe -xf "%bundle%" -C FrontierCorp-Windows || goto failed
echo Ready. Open FrontierCorp-Windows and run FrontierCorp.exe.
pause
exit /b 0
:failed
echo Download or verification failed. Check SHA256.txt and the internet connection.
pause
exit /b 1
