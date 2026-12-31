#!/bin/bash
# Starts the emulator engine without a window. Run it in the background to keep the emulator
# running, for example:
#   nohup bash start-emulator.sh > "$TAKU_ARM64_DIR/logs/emulator.log" 2>&1 &
#
# The emulator directory comes from install-emulator.sh and the system image from an extracted
# Taku OS emulator archive (a directory holding images.json and images/). The first start creates
# a virtual device for the image; later starts with the same image and name reuse its data.
#
# Optional settings:
#   TAKU_IMAGES_DIR     directory of the extracted emulator archive (default $TAKU_ARM64_DIR/taku-emu)
#   TAKU_AVD_NAME       name of the virtual device (default TakuOS_ARM64)
#   TAKU_CONSOLE_PORT   console port of the emulator; the adb port is the next one (default 5580)
#   TAKU_CORES          processor cores of the virtual device for a new device (default 16, 2-16)
#   TAKU_RAM_MB         memory of the virtual device in MiB for a new device (default 16384)
#   TAKU_GPU            graphics mode (default swiftshader_indirect, software rendering)
set -euo pipefail
. "$(dirname "$0")/settings.sh"

here=$(cd "$(dirname "$0")" && pwd)
emulator=$TAKU_ARM64_DIR/emulator
sdk=$TAKU_ARM64_DIR/sdk
images_dir=${TAKU_IMAGES_DIR:-$TAKU_ARM64_DIR/taku-emu}
name=${TAKU_AVD_NAME:-TakuOS_ARM64}
port=${TAKU_CONSOLE_PORT:-5580}
cores=${TAKU_CORES:-16}
ram=${TAKU_RAM_MB:-16384}
gpu=${TAKU_GPU:-swiftshader_indirect}

engine=$emulator/qemu/linux-aarch64/qemu-system-aarch64-headless
if [ ! -x "$engine" ]; then
    echo "No emulator installed under $emulator; run build-emulator.sh and install-emulator.sh first." >&2
    exit 1
fi
if [ ! -f "$images_dir/images.json" ]; then
    echo "No emulator image found in $images_dir; extract a Taku OS emulator archive there." >&2
    exit 1
fi
mkdir -p "$TAKU_ARM64_DIR/avd" "$sdk/platform-tools" "$sdk/platforms"

# The upstream launcher verifies the image against its receipt, adds the file names the emulator
# expects and writes the configuration of a new virtual device. Its functions are reused here;
# only the start itself differs, because the window program of this emulator build does not run
# through to the end on a host without a display.
python3 - "$here/../start.py" "$images_dir" "$TAKU_ARM64_DIR/avd" "$name" "$cores" "$ram" "$gpu" <<'PREPARE'
import runpy, sys
from pathlib import Path
start = runpy.run_path(sys.argv[1])
images, avd_home, name = Path(sys.argv[2]), Path(sys.argv[3]), sys.argv[4]
digest, abi = start['verify_images'](images)
if abi != 'arm64-v8a':
    raise SystemExit('The image is not an ARM64 image: ' + abi)
start['sdk_names'](images / 'images')
start['prepare_avd'](avd_home, name, images, digest, abi, int(sys.argv[5]), int(sys.argv[6]), sys.argv[7])
PREPARE

# On hosts whose security policy forbids running code placed in ordinary heap memory, the
# graphics library of the emulator crashes, because it generates code while it runs. Its memory
# then has to come from a different allocator. install-emulator.sh records whether this is such a
# host; fetch-host-libs.sh provides the allocator.
policy=$emulator/heap-code-policy.txt
preload=()
if [ -f "$policy" ] && grep -q denied "$policy"; then
    allocator=$TAKU_ARM64_LIBS/sysroot/usr/lib64/libjemalloc.so.2
    if [ -f "$allocator" ]; then
        preload=(LD_PRELOAD="$allocator${LD_PRELOAD:+:$LD_PRELOAD}")
    else
        echo "This host does not allow code in heap memory and $allocator is missing;" \
             "run fetch-host-libs.sh and install-emulator.sh again." >&2
        exit 1
    fi
fi

# The engine finds the software graphics libraries through the library path and keeps all of its
# files inside the working directory.
export ANDROID_AVD_HOME="$TAKU_ARM64_DIR/avd" ANDROID_SDK_ROOT="$sdk"
export ANDROID_USER_HOME="$HOME/.android" ANDROID_EMULATOR_HOME="$HOME/.android"
export LD_LIBRARY_PATH="$emulator/lib64/gles_swiftshader:$emulator/lib64${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
echo "Starting $name from $images_dir (console port $port, adb port $((port + 1)))"
cd "$emulator"
exec env "${preload[@]}" ./qemu/linux-aarch64/qemu-system-aarch64-headless -avd "$name" -port "$port" \
    -gpu "$gpu" -no-snapshot -no-metrics -no-boot-anim -no-window
