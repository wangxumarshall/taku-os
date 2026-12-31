#!/bin/bash
# Fetches the development files the emulator build needs from the X11 and sound libraries, for
# hosts where they are not installed and where system packages cannot be added. The packages are
# downloaded and unpacked under $TAKU_ARM64_DIR/libs/sysroot; nothing is installed system-wide and
# root is not needed.
#
# This covers 64-bit ARM hosts running openEuler 24.03. On other systems install the packages with
# the system package manager instead (on Debian or Ubuntu: libx11-dev libxcb1-dev libxkbcommon-dev
# libpulse-dev and the development packages of the X11 extensions).
#
# Optional settings:
#   TAKU_ARM64_RPM_REPO  base URL of an openEuler 24.03 repository
#                        (default https://repo.openeuler.org/openEuler-24.03-LTS-SP3)
set -euo pipefail
. "$(dirname "$0")/settings.sh"

repo=${TAKU_ARM64_RPM_REPO:-https://repo.openeuler.org/openEuler-24.03-LTS-SP3}
sysroot=$TAKU_ARM64_LIBS/sysroot
downloads=$TAKU_ARM64_DIR/downloads/rpms

x11_packages=(
    libX11-devel libX11 libxcb-devel libXau-devel libXdmcp-devel xorg-x11-proto-devel
    libXcursor-devel libXi-devel libXrandr-devel libXcomposite-devel libXdamage-devel
    libXfixes-devel libXext-devel libXrender-devel libxkbcommon-devel libxkbfile-devel
    libxcb libxcb-util-devel libxcb-image-devel libxcb-icccm-devel libxcb-keysyms-devel
    libxcb-render-util-devel libxcb-shm-devel libxcb-xinerama-devel libxcb-xkb-devel
    libxcb-randr-devel libxshmfence-devel libpulse pulseaudio-libs libsndfile libasyncns
    libxkbcommon-x11-devel libICE-devel libSM-devel wayland-devel libdrm-devel
    mesa-libEGL-devel mesa-libGL-devel
)
packages=("${x11_packages[@]}")
if [ -f /usr/include/X11/Xlib.h ] && [ -f /usr/include/xkbcommon/xkbcommon.h ]; then
    echo "The X11 development files are installed on this system; only the memory allocator is fetched."
    packages=()
fi
# An allocator that takes its memory as separate mappings. The emulator needs it on hosts that
# forbid running code from ordinary heap memory (see install-emulator.sh).
packages+=(jemalloc)

for tool in curl rpm2cpio cpio; do
    command -v "$tool" >/dev/null || { echo "$tool is needed to unpack the packages." >&2; exit 1; }
done

mkdir -p "$downloads" "$sysroot" "$TAKU_ARM64_DIR/tmp"
listing=$TAKU_ARM64_DIR/tmp/host-libs-listing.html
wanted=$TAKU_ARM64_DIR/tmp/host-libs-packages.txt
trap 'rm -f "$listing" "$wanted"' EXIT
: > "$wanted"
# The base repository carries a subset of the packages; the rest are in the complete repository.
for section in OS everything; do
    curl -fsSL --retry 3 -o "$listing" "$repo/$section/aarch64/Packages/"
    for package in "${packages[@]}"; do
        grep -q "/$package-[0-9]" "$wanted" && continue
        # Not every package is in every repository section; an empty result is fine here.
        file=$(grep -o -E "href=\"$package-[0-9][^\"]+\.rpm\"" "$listing" | grep -v -E 'i686|\.src\.rpm' \
            | sort -V | tail -n 1 | sed -E 's/href="(.*)"/\1/' || true)
        [ -n "$file" ] && echo "$section/aarch64/Packages/$file" >> "$wanted"
    done
done
[ -s "$wanted" ] || { echo "No packages were found under $repo." >&2; exit 1; }

while read -r package; do
    name=${package##*/}
    curl -fsSL --retry 3 -o "$downloads/$name" "$repo/$package"
    (cd "$sysroot" && rpm2cpio "$downloads/$name" | cpio -idm --quiet)
    echo "unpacked $name"
done < "$wanted"

test -f "$sysroot/usr/include/X11/Xlib.h" || [ -f /usr/include/X11/Xlib.h ]
test -f "$sysroot/usr/lib64/libjemalloc.so.2"
echo "Host libraries ready under $sysroot"
