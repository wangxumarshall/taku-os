#!/bin/bash
# Installs the emulator that build-emulator.sh produced into $TAKU_ARM64_DIR/emulator, adds the
# Qt runtime libraries that its user interface programs need, and records whether this host lets
# programs run code that they place in ordinary heap memory. The emulator needs that for its
# graphics library; start-emulator.sh reads the record.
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

# Hosts with a security policy such as SELinux in enforcing mode can forbid executing code in
# memory obtained from the standard allocator. A small program tries exactly that and the result
# is stored next to the emulator.
mkdir -p "$TAKU_ARM64_DIR/tmp"
probe_dir=$TAKU_ARM64_DIR/tmp/heap-code-probe
rm -rf "${probe_dir:?}"
mkdir -p "$probe_dir"
cat > "$probe_dir/probe.c" <<'PROBE'
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>

int main(void) {
    size_t size = 8192;
    unsigned char *memory = malloc(size);
    memset(memory, 0, size);
    unsigned char *page = (unsigned char *)(((unsigned long)memory + 4095) & ~(unsigned long)4095);
    int result = mprotect(page, 4096, PROT_READ | PROT_WRITE | PROT_EXEC);
    puts(result == 0 ? "allowed" : "denied");
    return 0;
}
PROBE
if gcc -o "$probe_dir/probe" "$probe_dir/probe.c" && result=$("$probe_dir/probe"); then
    echo "$result" > "$install_dir/heap-code-policy.txt"
    echo "Running code from heap memory is $result on this host."
else
    echo "Could not determine whether this host allows code in heap memory." >&2
    exit 1
fi
rm -rf "${probe_dir:?}"
