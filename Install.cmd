@echo off
setlocal
cd /d "%~dp0"
copy /b FrontierCorp.zip.part* FrontierCorp-Windows-x64.zip >nul || goto failed
certutil -hashfile FrontierCorp-Windows-x64.zip SHA256 | findstr /i 4b3bafcb31e0ba79abf8560ea353a3c699c4528fff39d8cf6b9f049fb2bbd4b3 >nul || goto failed
tar -xf FrontierCorp-Windows-x64.zip || goto failed
start "" FrontierCorp.exe
exit /b
:failed
echo Installation failed.
pause
