#!/bin/sh
set -eu
usage() {
    echo "usage: adapt.sh IMAGES [--composer FILE] [--tasks FILE] [--gpu FILE] [--overlay TOOL --key FILE]" >&2
    exit 2
}
[ $# -ge 1 ] || usage
disk=$1/system.disk
shift
composer=
tasks=
gpu=
overlay=
key=
while [ $# -gt 0 ]; do
    case $1 in
        --composer) [ $# -ge 2 ] || usage; composer=$2; shift 2 ;;
        --tasks) [ $# -ge 2 ] || usage; tasks=$2; shift 2 ;;
        --gpu) [ $# -ge 2 ] || usage; gpu=$2; shift 2 ;;
        --overlay) [ $# -ge 2 ] || usage; overlay=$2; shift 2 ;;
        --key) [ $# -ge 2 ] || usage; key=$2; shift 2 ;;
        *) usage ;;
    esac
done
[ -z "$overlay" ] || [ -n "$key" ] || usage
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d "${TMPDIR:-/var/tmp}/adapt.XXXXXX")
trap 'rm -rf "$work"' EXIT

partition() {
    start=$(sfdisk -d "$disk" | grep "name=\"$1\"" | sed 's/.*start= *\([0-9]*\).*/\1/')
    echo "$disk?offset=$((start * 512))"
}

check() {
    e2fsck -fn "$(partition "$1")" >/dev/null 2>&1 || {
        echo "adapt.sh: the $1 file system is damaged" >&2
        exit 1
    }
}

dump() {
    debugfs -R "dump $2 $3" "$(partition "$1")" 2>/dev/null
}

replace() {
    debugfs -w -f - "$(partition "$1")" >/dev/null 2>&1 <<EOF
cd $2
rm $3
write $4 $3
sif $3 uid 0
sif $3 gid ${7:-0}
sif $3 mode $6
ea_set $3 security.selinux $5\\000
EOF
}

discard() {
    debugfs -R "ls -p $2" "$(partition "$1")" 2>/dev/null | awk -F/ 'NF > 6 { print $3, $6 }' | while read -r mode name; do
        case $name in
            .|..|"") ;;
            *)
                case $mode in
                    04*) discard "$1" "$2/$name" ;;
                    *) debugfs -w -R "rm $2/$name" "$(partition "$1")" >/dev/null 2>&1 ;;
                esac
                ;;
        esac
    done
    debugfs -w -R "rmdir $2" "$(partition "$1")" >/dev/null 2>&1
}

append() {
    grep -qxF "$2" "$1" || printf '%s\n' "$2" >> "$1"
}

dump vendor /etc/selinux/vendor_file_contexts "$work/contexts"
sed -i '/^\/dev\/block\/nvme0n/d' "$work/contexts"
for name in system system_ext product vendor odm vendor_dlkm system_dlkm; do
    append "$work/contexts" "/dev/block/by-name/$name	u:object_r:system_block_device:s0"
done
append "$work/contexts" "/dev/block/by-name/metadata	u:object_r:metadata_block_device:s0"
append "$work/contexts" "/dev/block/by-name/userdata	u:object_r:userdata_block_device:s0"
append "$work/contexts" "/dev/block/by-name/sinty_inbox	u:object_r:sinty_inbox_block_device:s0"
append "$work/contexts" "/dev/sinty-pipe	u:object_r:sinty_pipe_device:s0"
append "$work/contexts" "/dev/socket/sinty_gpu	u:object_r:sinty_gpu_socket:s0"
replace vendor /etc/selinux vendor_file_contexts "$work/contexts" u:object_r:vendor_configs_file:s0 0100644

dump vendor /etc/ueventd.rc "$work/ueventd.rc"
append "$work/ueventd.rc" "/dev/block/by-name/sinty_inbox 0440 root system"
append "$work/ueventd.rc" "/dev/sinty-pipe 0660 system graphics"
replace vendor /etc ueventd.rc "$work/ueventd.rc" u:object_r:vendor_configs_file:s0 0100644

dump vendor /etc/init/dlkm_loader_mainline.rc "$work/dlkm.rc"
if [ -s "$work/dlkm.rc" ]; then
    sed -i '/^ *start vendor.dlkm_loader_mainline$/d' "$work/dlkm.rc"
    replace vendor /etc/init dlkm_loader_mainline.rc "$work/dlkm.rc" u:object_r:vendor_configs_file:s0 0100644
fi

cat > "$work/features.xml" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<permissions>
    <unavailable-feature name="android.hardware.bluetooth" />
    <unavailable-feature name="android.hardware.bluetooth_le" />
</permissions>
EOF
replace vendor /etc/permissions sinty-microvm.xml "$work/features.xml" u:object_r:vendor_configs_file:s0 0100644

{
    echo '<ports>'
    for head in 0 1 2 3 4 5 6 7; do
        echo "    <port display=\"$head\" input=\"sinty-input/head$head\" />"
    done
    echo '</ports>'
} > "$work/ports.xml"
replace vendor /etc input-port-associations.xml "$work/ports.xml" u:object_r:vendor_configs_file:s0 0100644

cat > "$work/graphics.rc" <<EOF
on early-init && property:ro.boot.gpu=vkms
    setprop ro.vendor.graphics \${ro.boot.graphics:-swiftshader}
EOF
replace vendor /etc/init sinty-graphics.rc "$work/graphics.rc" u:object_r:vendor_configs_file:s0 0100644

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
    rule='(allow hal_graphics_composer_default self (netlink_kobject_uevent_socket (setopt)))'
    dump vendor /etc/selinux/vendor_sepolicy.cil "$work/vendor.cil"
    grep -vxF "$rule" "$work/vendor.cil" > "$work/vendor.base"
    { cat "$work/vendor.base"; echo "$rule"; } > "$work/vendor.cil"
    replace vendor /etc/selinux vendor_sepolicy.cil "$work/vendor.cil" u:object_r:vendor_configs_file:s0 0100644
    debugfs -w -R "rm /apex/com.android.hardware.graphics.composer.drm_hwcomposer_upstream.apex" "$(partition vendor)" >/dev/null 2>&1
fi

if [ -n "$overlay" ]; then
    "$overlay" --name app.sinty.heads --key "$key" -o "$work/heads.apk" \
        --bool config_localDisplaysMirrorContent=false
    replace vendor /overlay SintyHeads.apk "$work/heads.apk" u:object_r:vendor_overlay_file:s0 0100644
fi

if [ -n "$gpu" ]; then
    replace vendor /etc/init sinty-gpu.rc "$here/gpu/sinty-gpu-vendor.rc" u:object_r:vendor_configs_file:s0 0100644
fi

dump vendor /etc/selinux/plat_sepolicy_vers.txt "$work/version"
check vendor

if [ -n "$tasks" ] || [ -n "$gpu" ]; then
    dump system_ext /etc/selinux/system_ext_sepolicy.cil "$work/policy.cil"
    dump system_ext /etc/selinux/system_ext_file_contexts "$work/ext_contexts"
    dump system_ext "/etc/selinux/mapping/$(cat "$work/version").cil" "$work/mapping.cil"
    grep -v 'sinty_' "$work/policy.cil" > "$work/policy.base"
    cp "$work/policy.base" "$work/policy.cil"
    for part in ${tasks:+tasks/sinty-tasks} ${gpu:+gpu/sinty-gpu}; do
        cat "$here/$part.cil" >> "$work/policy.cil"
        while read -r line; do
            append "$work/ext_contexts" "$line"
        done < "$here/$(dirname "$part")/file_contexts"
    done
    cat "$work/policy.cil" "$work/mapping.cil" | sha256sum | cut -d' ' -f1 > "$work/hash"
    if [ -n "$tasks" ]; then
        replace system_ext /bin sinty-tasks "$tasks" u:object_r:sinty_tasks_exec:s0 0100755 2000
        replace system_ext /etc/init sinty-tasks.rc "$here/tasks/sinty-tasks.rc" u:object_r:system_file:s0 0100644
        discard system_ext /priv-app/LineageSetupWizard
    fi
    if [ -n "$gpu" ]; then
        replace system_ext /bin sinty-gpu "$gpu" u:object_r:sinty_gpu_exec:s0 0100755 2000
        replace system_ext /etc/init sinty-gpu.rc "$here/gpu/sinty-gpu.rc" u:object_r:system_file:s0 0100644
    fi
    replace system_ext /etc/selinux system_ext_sepolicy.cil "$work/policy.cil" u:object_r:system_file:s0 0100644
    replace system_ext /etc/selinux system_ext_file_contexts "$work/ext_contexts" u:object_r:file_contexts_file:s0 0100644
    replace system_ext /etc/selinux system_ext_sepolicy_and_mapping.sha256 "$work/hash" u:object_r:system_file:s0 0100644
    check system_ext
fi
