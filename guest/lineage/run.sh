#!/bin/sh
set -eu
if [ $# -lt 3 ]; then
    echo "usage: run.sh MONITOR IMAGES DATA [MONITOR-OPTIONS...]" >&2
    exit 2
fi
monitor=$1
images=$2
data=$3
shift 3
exec "$monitor" --kernel "$images/kernel" --initrd "$images/initrd.img" \
    --disk "$images/system.disk" --data "$data" \
    --memory 4096 --pixel-order xbgr --sinty-input \
    --append "console=ttyS0 ${GUEST_CONSOLE:-} printk.devkmsg=on loop.max_part=7 \
androidboot.hardware=virtio androidboot.fstab_suffix=sinty androidboot.boot_devices=any \
androidboot.gpu=vkms androidboot.graphics=swiftshader androidboot.verifiedbootstate=orange \
androidboot.hypervisor.version=1 androidboot.hypervisor.vm.supported=1 \
androidboot.hypervisor.protected_vm.supported=0 androidboot.lcd_density=160 ${GUEST_APPEND:-}" "$@"
