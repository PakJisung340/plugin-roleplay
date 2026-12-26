#!/bin/bash
# Build PKG installer. Butuh: OO_PS4_TOOLCHAIN, GOLDHEN_SDK, clang, ld.lld. Hasil di installer/out/
set -euo pipefail
cd "$(dirname "$0")"
TC="$OO_PS4_TOOLCHAIN"; BIN="$TC/bin/linux"
CID=IV0000-RPLY00001_00-ROLEPLAYINSTALL0
export DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=1
rm -rf out && mkdir -p out/obj out/sce_sys/about out/sce_module

for f in main.c "$GOLDHEN_SDK/source/GoldHEN.c" "$GOLDHEN_SDK/source/Syscall.c"; do
  clang --target=x86_64-pc-freebsd12-elf -fPIC -funwind-tables -O2 -c -isysroot "$TC" -isystem "$TC/include" \
        -I"$GOLDHEN_SDK/include" -o "out/obj/$(basename "${f%.c}").o" "$f"
done
ld.lld -m elf_x86_64 -pie --script "$TC/link.x" --eh-frame-hdr -L"$TC/lib" \
  -lc -lkernel -lSceNet -lSceSysmodule -lSceSystemService "$TC/lib/crt1.o" out/obj/*.o -o out/obj/installer.elf

cp icon0.png out/sce_sys/icon0.png
S="$TC/samples/hello_world"
cp "$S/sce_sys/about/right.sprx" out/sce_sys/about/
cp "$S/sce_module/libc.prx" "$S/sce_module/libSceFios2.prx" out/sce_module/

cd out
"$BIN/create-fself" -in=obj/installer.elf -out=obj/installer.oelf --eboot eboot.bin --paid 0x3800000000000011
P="$BIN/PkgTool.Core"; SFO=sce_sys/param.sfo
"$P" sfo_new $SFO
set_() { "$P" sfo_setentry $SFO "$1" --type "$2" --maxsize "$3" --value "$4"; }
set_ APP_TYPE Integer 4 1
set_ APP_VER Utf8 8 01.00
set_ ATTRIBUTE Integer 4 0
set_ CATEGORY Utf8 4 gd
set_ CONTENT_ID Utf8 48 "$CID"
set_ DOWNLOAD_DATA_SIZE Integer 4 0
set_ SYSTEM_VER Integer 4 0
set_ TITLE Utf8 128 "Roleplay Installer"
set_ TITLE_ID Utf8 12 RPLY00001
set_ VERSION Utf8 8 01.00
"$BIN/create-gp4" -out pkg.gp4 --content-id=$CID --files "eboot.bin sce_sys/about/right.sprx sce_sys/param.sfo sce_sys/icon0.png sce_module/libc.prx sce_module/libSceFios2.prx"
"$P" pkg_build pkg.gp4 .
ls -l ./*.pkg
