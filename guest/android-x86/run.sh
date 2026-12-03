#!/bin/sh
set -eu
if [ $# -lt 2 ]; then
    echo "usage: run.sh MONITOR IMAGES [MONITOR-OPTIONS...]" >&2
    exit 2
fi
here=$(cd "$(dirname "$0")" && pwd)
monitor=$1
images=$2
shift 2
apps=""
for apk in "$images"/apps/*.apk; do
    [ -f "$apk" ] && apps="$apps --file vm/apps/$(basename "$apk")=$apk"
done
exec "$monitor" --kernel "$images/kernel" --initrd "$images/initrd.img" \
    --file init="$here/init" \
    --file vm/ramdisk.img="$images/ramdisk.img" \
    --file vm/system.sfs="$images/system.sfs" \
    --file vm/scripts/9-apps="$here/scripts/9-apps" \
    $apps \
    --memory 4096 --window \
    --append "console=ttyS0 root=/dev/ram0 ROOT=/vm SRC= DATA= androidboot.selinux=permissive HWACCEL=0 DPI=160 SETUPWIZARD=0" "$@"
