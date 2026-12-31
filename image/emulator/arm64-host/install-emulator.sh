#!/bin/bash
# Installs the emulator that build-emulator.sh produced into $TAKU_ARM64_DIR/emulator and adds the
# Qt runtime libraries that its user interface programs need.
set -euo pipefail
. "$(dirname "$0")/settings.sh"

built=$TAKU_ARM64_BUILD/objs/distribution/emulator
qt_libs=$TAKU_ARM64_SRC/prebuilts/android-emulator-build/qt/linux-aarch64/lib
install_dir=$TAKU_ARM64_DIR/emulator

if [ ! -x "$built/qemu/linux-aarch64/qemu-system-aarch64-headless" ]; then
    echo "No built emulator found under $built; run build-emulator.sh first." >&2
    exit 1
fi
if [ -d "$install_dir" ]; then
    rm -rf "${install_dir:?}"
fi
mkdir -p "$install_dir"
cp -a "$built/." "$install_dir/"

# The headless engine needs no Qt. The other programs of the distribution, such as the emulator
# window and emulator-check, load the Qt libraries that come with the Qt package of the source
# tree; the build does not copy them into the distribution.
qt_count=0
for library in "$qt_libs"/libQt6*AndroidEmu.so.6; do
    [ -f "$library" ] || continue
    cp -n "$library" "$install_dir/lib64/"
    qt_count=$((qt_count + 1))
done

echo "Installed the emulator into $install_dir ($qt_count Qt libraries added to lib64)"
echo "Programs and their library needs (entries after 'not found' would be missing):"
for program in emulator qemu/linux-aarch64/qemu-system-aarch64-headless; do
    missing=$(LD_LIBRARY_PATH="$install_dir/lib64" ldd "$install_dir/$program" | awk '/not found/ {print $1}' | sort -u | tr '\n' ' ')
    echo "  $program: ${missing:-none}"
done
