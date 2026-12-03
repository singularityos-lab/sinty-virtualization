#!/bin/sh
set -eu
if [ $# -ne 1 ]; then
    echo "usage: adapt.sh IMAGES" >&2
    exit 2
fi
disk=$1/system.disk
work=$(mktemp -d "${TMPDIR:-/var/tmp}/adapt.XXXXXX")
trap 'rm -rf "$work"' EXIT

layout=$(sfdisk -d "$disk" | grep 'name="vendor"')
start=$(echo "$layout" | sed 's/.*start= *\([0-9]*\).*/\1/')
size=$(echo "$layout" | sed 's/.*size= *\([0-9]*\).*/\1/')
dd if="$disk" of="$work/vendor.img" bs=512 skip="$start" count="$size" status=none

debugfs -R "dump /etc/selinux/vendor_file_contexts $work/contexts" "$work/vendor.img" 2>/dev/null
debugfs -R "dump /build.prop $work/build.prop" "$work/vendor.img" 2>/dev/null

append() {
    grep -qxF "$2" "$1" || printf '%s\n' "$2" >> "$1"
}
append "$work/contexts" "/dev/block/nvme0n1p[1-7]	u:object_r:system_block_device:s0"
append "$work/contexts" "/dev/block/nvme0n2p1	u:object_r:metadata_block_device:s0"
append "$work/contexts" "/dev/block/nvme0n2p2	u:object_r:userdata_block_device:s0"

replace() {
    debugfs -w -f - "$work/vendor.img" >/dev/null 2>&1 <<EOF
cd $1
rm $2
write $3 $2
sif $2 uid 0
sif $2 gid 0
sif $2 mode $5
ea_set $2 security.selinux $4\\000
EOF
}
replace /etc/selinux vendor_file_contexts "$work/contexts" u:object_r:vendor_configs_file:s0 0100644
replace / build.prop "$work/build.prop" u:object_r:vendor_file:s0 0100600

e2fsck -fn "$work/vendor.img" >/dev/null 2>&1
dd if="$work/vendor.img" of="$disk" bs=512 seek="$start" conv=notrunc status=none
