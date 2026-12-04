#!/bin/sh
set -eu
if [ $# -lt 1 ] || [ $# -gt 2 ]; then
    echo "usage: adapt.sh IMAGES [COMPOSER]" >&2
    exit 2
fi
disk=$1/system.disk
composer=${2:-}
work=$(mktemp -d "${TMPDIR:-/var/tmp}/adapt.XXXXXX")
trap 'rm -rf "$work"' EXIT

layout=$(sfdisk -d "$disk" | grep 'name="vendor"')
start=$(echo "$layout" | sed 's/.*start= *\([0-9]*\).*/\1/')
size=$(echo "$layout" | sed 's/.*size= *\([0-9]*\).*/\1/')
dd if="$disk" of="$work/vendor.img" bs=512 skip="$start" count="$size" status=none

debugfs -R "dump /etc/selinux/vendor_file_contexts $work/contexts" "$work/vendor.img" 2>/dev/null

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
sif $2 gid ${6:-0}
sif $2 mode $5
ea_set $2 security.selinux $4\\000
EOF
}
replace /etc/selinux vendor_file_contexts "$work/contexts" u:object_r:vendor_configs_file:s0 0100644

debugfs -R "dump /etc/init/dlkm_loader_mainline.rc $work/dlkm.rc" "$work/vendor.img" 2>/dev/null
if [ -s "$work/dlkm.rc" ]; then
    sed -i '/^ *start vendor.dlkm_loader_mainline$/d' "$work/dlkm.rc"
    replace /etc/init dlkm_loader_mainline.rc "$work/dlkm.rc" u:object_r:vendor_configs_file:s0 0100644
fi

cat > "$work/features.xml" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<permissions>
    <unavailable-feature name="android.hardware.bluetooth" />
    <unavailable-feature name="android.hardware.bluetooth_le" />
</permissions>
EOF
replace /etc/permissions sinty-microvm.xml "$work/features.xml" u:object_r:vendor_configs_file:s0 0100644

if [ -n "$composer" ]; then
    service=android.hardware.composer.hwc3-service.sinty
    replace /bin/hw $service "$composer" u:object_r:hal_graphics_composer_default_exec:s0 0100755 2000
    cat > "$work/composer.rc" <<EOF
service vendor.hwcomposer-3.sinty /vendor/bin/hw/$service
    class hal animation
    interface aidl android.hardware.graphics.composer3.IComposer/default
    user system
    group graphics drmrpc
    capabilities SYS_NICE
    onrestart restart surfaceflinger
EOF
    replace /etc/init hwc3-sinty.rc "$work/composer.rc" u:object_r:vendor_configs_file:s0 0100644
    cat > "$work/composer.xml" <<EOF
<manifest version="9.0" type="device">
    <hal format="aidl">
        <name>android.hardware.graphics.composer3</name>
        <version>4</version>
        <fqname>IComposer/default</fqname>
    </hal>
</manifest>
EOF
    replace /etc/vintf/manifest hwc3-sinty.xml "$work/composer.xml" u:object_r:vendor_configs_file:s0 0100644
    debugfs -w -R "rm /apex/com.android.hardware.graphics.composer.drm_hwcomposer_upstream.apex" "$work/vendor.img" >/dev/null 2>&1
fi

e2fsck -fn "$work/vendor.img" >/dev/null 2>&1
dd if="$work/vendor.img" of="$disk" bs=512 seek="$start" conv=notrunc status=none
