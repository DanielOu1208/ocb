@echo off
cd /d C:\Users\MorePC\ocb
"C:\Program Files\LLVM\bin\clang.exe" -O2 -o ocb-bell.exe ocb_bell.c
if errorlevel 1 goto fail
copy /Y ocb-bell.exe C:\Users\MorePC\.local\bin\ocb-bell.exe
if errorlevel 1 goto fail
echo BELL_BUILT
exit /b 0
:fail
echo BELL_BUILD_FAILED
exit /b 1
