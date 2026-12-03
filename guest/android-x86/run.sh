#!/bin/sh
set -eu
if [ $# -lt 3 ]; then
    echo "usage: run.sh MONITOR IMAGES DATA [MONITOR-OPTIONS...]" >&2
    exit 2
fi
here=$(cd "$(dirname "$0")" && pwd)
monitor=$1
images=$2
data=$3
shift 3
apps=""
for apk in "$images"/apps/*.apk; do
    [ -f "$apk" ] && apps="$apps --file vm/apps/$(basename "$apk")=$apk"
done
exec "$monitor" --kernel "$images/kernel" --initrd "$images/initrd.img" \
    --file init="$here/init" \
    --file vm/ramdisk.img="$images/ramdisk.img" \
    --file vm/scripts/9-apps="$here/scripts/9-apps" \
    $apps \
    --disk "$images/system.sfs" --data "$data" \
    --memory 4096 --window \
    --append "console=ttyS0 root=/dev/ram0 ROOT=/vm SRC= SYSTEM=/dev/nvme0n1 DATA=nvme0n2 androidboot.selinux=permissive HWACCEL=0 DPI=160 SETUPWIZARD=0" "$@"
