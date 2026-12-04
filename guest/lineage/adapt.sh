#!/bin/sh
set -eu
usage() {
    echo "usage: adapt.sh IMAGES [--composer FILE] [--tasks FILE]" >&2
    exit 2
}
[ $# -ge 1 ] || usage
disk=$1/system.disk
shift
composer=
tasks=
while [ $# -gt 0 ]; do
    case $1 in
        --composer) [ $# -ge 2 ] || usage; composer=$2; shift 2 ;;
        --tasks) [ $# -ge 2 ] || usage; tasks=$2; shift 2 ;;
        *) usage ;;
    esac
done
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d "${TMPDIR:-/var/tmp}/adapt.XXXXXX")
trap 'rm -rf "$work"' EXIT

extract() {
    layout=$(sfdisk -d "$disk" | grep "name=\"$1\"")
    echo "$layout" | sed 's/.*start= *\([0-9]*\).*/\1/' > "$work/$1.start"
    size=$(echo "$layout" | sed 's/.*size= *\([0-9]*\).*/\1/')
    dd if="$disk" of="$work/$1.img" bs=512 skip="$(cat "$work/$1.start")" count="$size" status=none
}

store() {
    e2fsck -fn "$work/$1.img" >/dev/null 2>&1
    dd if="$work/$1.img" of="$disk" bs=512 seek="$(cat "$work/$1.start")" conv=notrunc status=none
}

dump() {
    debugfs -R "dump $2 $3" "$work/$1.img" 2>/dev/null
}

replace() {
    debugfs -w -f - "$work/$1.img" >/dev/null 2>&1 <<EOF
cd $2
rm $3
write $4 $3
sif $3 uid 0
sif $3 gid ${7:-0}
sif $3 mode $6
ea_set $3 security.selinux $5\\000
EOF
}

append() {
    grep -qxF "$2" "$1" || printf '%s\n' "$2" >> "$1"
}

extract vendor
dump vendor /etc/selinux/vendor_file_contexts "$work/contexts"
append "$work/contexts" "/dev/block/nvme0n1p[1-7]	u:object_r:system_block_device:s0"
append "$work/contexts" "/dev/block/nvme0n2p1	u:object_r:metadata_block_device:s0"
append "$work/contexts" "/dev/block/nvme0n2p2	u:object_r:userdata_block_device:s0"
replace vendor /etc/selinux vendor_file_contexts "$work/contexts" u:object_r:vendor_configs_file:s0 0100644

dump vendor /etc/init/dlkm_loader_mainline.rc "$work/dlkm.rc"
if [ -s "$work/dlkm.rc" ]; then
    sed -i '/^ *start vendor.dlkm_loader_mainline$/d' "$work/dlkm.rc"
    replace vendor /etc/init dlkm_loader_mainline.rc "$work/dlkm.rc" u:object_r:vendor_configs_file:s0 0100644
fi

freeform=
[ -n "$tasks" ] && freeform='    <feature name="android.software.freeform_window_management" />'
cat > "$work/features.xml" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<permissions>
    <unavailable-feature name="android.hardware.bluetooth" />
    <unavailable-feature name="android.hardware.bluetooth_le" />
$freeform
</permissions>
EOF
replace vendor /etc/permissions sinty-microvm.xml "$work/features.xml" u:object_r:vendor_configs_file:s0 0100644

if [ -n "$composer" ]; then
    service=android.hardware.composer.hwc3-service.sinty
    replace vendor /bin/hw $service "$composer" u:object_r:hal_graphics_composer_default_exec:s0 0100755 2000
    cat > "$work/composer.rc" <<EOF
service vendor.hwcomposer-3.sinty /vendor/bin/hw/$service
    class hal animation
    interface aidl android.hardware.graphics.composer3.IComposer/default
    user system
    group graphics drmrpc
    capabilities SYS_NICE
    onrestart restart surfaceflinger
EOF
    replace vendor /etc/init hwc3-sinty.rc "$work/composer.rc" u:object_r:vendor_configs_file:s0 0100644
    cat > "$work/composer.xml" <<EOF
<manifest version="9.0" type="device">
    <hal format="aidl">
        <name>android.hardware.graphics.composer3</name>
        <version>4</version>
        <fqname>IComposer/default</fqname>
    </hal>
</manifest>
EOF
    replace vendor /etc/vintf/manifest hwc3-sinty.xml "$work/composer.xml" u:object_r:vendor_configs_file:s0 0100644
    debugfs -w -R "rm /apex/com.android.hardware.graphics.composer.drm_hwcomposer_upstream.apex" "$work/vendor.img" >/dev/null 2>&1
fi

dump vendor /etc/selinux/plat_sepolicy_vers.txt "$work/version"
store vendor

if [ -n "$tasks" ]; then
    extract system_ext
    dump system_ext /etc/selinux/system_ext_sepolicy.cil "$work/policy.cil"
    dump system_ext /etc/selinux/system_ext_file_contexts "$work/ext_contexts"
    dump system_ext "/etc/selinux/mapping/$(cat "$work/version").cil" "$work/mapping.cil"
    grep -q '(type sinty_tasks)' "$work/policy.cil" || cat "$here/tasks/sinty-tasks.cil" >> "$work/policy.cil"
    while read -r line; do
        append "$work/ext_contexts" "$line"
    done < "$here/tasks/file_contexts"
    cat "$work/policy.cil" "$work/mapping.cil" | sha256sum | cut -d' ' -f1 > "$work/hash"
    replace system_ext /bin sinty-tasks "$tasks" u:object_r:sinty_tasks_exec:s0 0100755 2000
    replace system_ext /etc/init sinty-tasks.rc "$here/tasks/sinty-tasks.rc" u:object_r:system_file:s0 0100644
    replace system_ext /etc/selinux system_ext_sepolicy.cil "$work/policy.cil" u:object_r:system_file:s0 0100644
    replace system_ext /etc/selinux system_ext_file_contexts "$work/ext_contexts" u:object_r:file_contexts_file:s0 0100644
    replace system_ext /etc/selinux system_ext_sepolicy_and_mapping.sha256 "$work/hash" u:object_r:system_file:s0 0100644
    store system_ext
fi
