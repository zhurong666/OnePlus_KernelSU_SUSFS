### AnyKernel3 Ramdisk Mod Script for Realme GT 2 Pro (RMX3300 / RE547F)
## osm0sis @ xda-developers

### AnyKernel setup
# global properties
properties() { '
kernel.string=RMX3300-SUSFS-Kernel (5.10.226-android12-9-o)
do.devicecheck=1
do.modules=0
do.systemless=0
do.cleanup=1
do.cleanuponabort=0
do.check_boot_version=1
device.name1=RE547F
device.name2=RMX3300
device.name3=RMX3300CN
device.name4=
device.name5=
supported.versions=15
supported.patchlevels=
supported.vendorpatchlevels=
keycheck.timeout=10
'; } # end properties

### AnyKernel install
## boot shell variables
block=boot
is_slot_device=auto
ramdisk_compression=auto
patch_vbmeta_flag=0
no_magisk_check=1

# import functions/variables and setup patching - see for reference (DO NOT REMOVE)
. tools/ak3-core.sh

ui_print " "
ui_print "=========================================="
ui_print " RMX3300 (RE547F) Dedicated Kernel Flasher"
ui_print "=========================================="

# Verify running kernel matches android12-5.10 GKI baseline
kernel_version=$(cat /proc/version | awk -F '-' '{print $1}' | awk '{print $3}')
case $kernel_version in
    5.10*) ksu_supported=true ;;
    *) ksu_supported=false ;;
esac

ui_print "  -> Detected kernel: $(uname -r)"
ui_print "  -> Active slot    : ${SLOT:-N/A}"
ui_print "  -> 5.10 GKI match : $ksu_supported"
$ksu_supported || abort "  -> Unsupported kernel version ($kernel_version). Aborting safely."

# Boot image unpack -> replace Image ONLY -> preserve stock ramdisk / vendor_boot / dtbo / vbmeta
ui_print "  -> Splitting current boot image (preserving stock ramdisk)..."
split_boot

if [ -f "$SPLITIMG/ramdisk.cpio" ]; then
    unpack_ramdisk
    # If current boot ramdisk was patched with KernelSU LKM, restore stock init
    # so built-in GKI CONFIG_KSU=y does not collide with leftover ksuinit/kernelsu.ko.
    if [ -f "$RAMDISK/init.real" ] && [ -f "$RAMDISK/kernelsu.ko" ]; then
        ui_print "  -> Detected KernelSU LKM in ramdisk; restoring stock init..."
        rm -f "$RAMDISK/kernelsu.ko" "$RAMDISK/ksu_config"
        mv -f "$RAMDISK/init.real" "$RAMDISK/init"
        chmod 750 "$RAMDISK/init"
    fi
    write_boot
else
    flash_boot
fi

ui_print " "
ui_print "  -> Done! Stock vendor_boot / dtbo / vbmeta were NOT modified."
ui_print "  -> Recovery tip: Keep stock_boot.img backed up for:"
ui_print "     fastboot flash boot${SLOT:-_a} stock_boot.img"
ui_print " "
