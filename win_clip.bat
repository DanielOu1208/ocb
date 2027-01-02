@echo off
set PATH=C:\Users\MorePC\.blood-dl\unzipped\bin;C:\Program Files\LLVM\bin;%PATH%
set BLOOD_CC=C:\Program Files\LLVM\bin\clang.exe
cd /d C:\Users\MorePC\ocb
clang -O2 -D_CRT_SECURE_NO_WARNINGS -o ocb-clip.exe ocb_clip.c -luser32 -lgdi32 -lshell32
if errorlevel 1 goto fail
copy /Y ocb-clip.exe C:\Users\MorePC\.local\bin\ocb-clip.exe
if errorlevel 1 goto fail
C:\Users\MorePC\.local\bin\ocb-clip.exe C:\Users\MorePC\ocb\clip-test.png
echo CLIP_EXIT=%ERRORLEVEL%
if exist C:\Users\MorePC\ocb\clip-test.png dir C:\Users\MorePC\ocb\clip-test.png
exit /b 0
:fail
echo CLIP_BUILD_FAILED
exit /b 1
