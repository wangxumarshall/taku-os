#!/bin/bash
# Builds the Android Emulator on an ARM64 Linux host, for ARM64 Linux hosts, from the source that
# fetch-source.sh downloaded. The result is a normal emulator directory that can run ARM64 system
# images with KVM. Run fetch-host-libs.sh first when the X11 development files are not installed.
#
# The upstream build assumes an x86_64 host and a cross compiler, and it ships several host tools
# as x86_64 programs only. This script therefore points the build at this host's own compiler and
# tools. The changes it makes are limited to the source checkout under $TAKU_ARM64_DIR and are
# described in README.md.
#
# Optional settings:
#   BUILD_JOBS  number of parallel compile jobs (default: one per processor)
#   CLEAN       set to 1 to delete the previous build output first
set -uo pipefail
. "$(dirname "$0")/settings.sh"

q=$TAKU_ARM64_SRC/external/qemu
native=$TAKU_ARM64_TOOLCHAIN/native
stubs=$TAKU_ARM64_TOOLCHAIN/stubs
out=$TAKU_ARM64_BUILD/objs
jobs=${BUILD_JOBS:-$(nproc)}

if [ "$(uname -m)" != aarch64 ]; then
    echo "This script builds the emulator for ARM64 Linux hosts and must run on such a host." >&2
    exit 1
fi
if [ ! -f "$q/android/build/python/cmake.py" ]; then
    echo "Emulator source not found under $TAKU_ARM64_SRC; run fetch-source.sh first." >&2
    exit 1
fi

# Where the build tools of this host are. The compiler is the one with the name g++ here.
declare -A tool=()
for name in gcc g++ ld as ar ranlib strings nm objdump objcopy strip cmake ctest cpack ninja python3; do
    path=$(command -v "$name") || { echo "$name is needed to build the emulator." >&2; exit 1; }
    tool[$name]=$path
done
mkdir -p "$native" "$stubs" "$out" "$TAKU_ARM64_LOGS" "$TAKU_ARM64_SRC/prebuilts/clang/host/linux-x86"
export PATH="$stubs:$PATH"

# Compiler wrappers with the names the upstream toolchain generator expects from a cross compiler.
# The X11 and sound development files, when fetched by fetch-host-libs.sh, are not installed
# system-wide, so the compilers are told where to find them.
sysroot=$TAKU_ARM64_LIBS/sysroot/usr
compiler_flags=()
if [ -f "$sysroot/include/X11/Xlib.h" ]; then
    compiler_flags=(-isystem "$sysroot/include" -L "$sysroot/lib64")
fi
make_wrapper() {   # name, program, extra arguments...
    local name=$1 program=$2
    shift 2
    { echo '#!/bin/sh'; printf 'exec %q' "$program"
      if [ $# -gt 0 ]; then printf ' %q' "$@"; fi
      echo ' "$@"'; } > "$native/aarch64-linux-gnu-$name"
    chmod +x "$native/aarch64-linux-gnu-$name"
}
for name in cc gcc clang; do make_wrapper "$name" "${tool[gcc]}" "${compiler_flags[@]}"; done
for name in c++ g++ clang++ cpp; do make_wrapper "$name" "${tool[g++]}" "${compiler_flags[@]}"; done
make_wrapper ld "${tool[ld]}"
for name in as ar ranlib strings nm objdump objcopy strip; do make_wrapper "$name" "${tool[$name]}"; done
# Clang-tidy is optional in the build and the DLL tool is only used for Windows targets.
for name in clang-tidy aarch64-linux-gnu-dlltool; do
    printf '#!/bin/sh\nexit 0\n' > "$native/aarch64-linux-gnu-$name"
    chmod +x "$native/aarch64-linux-gnu-$name"
done

# Breakpad's symbol dumper and uploader exist only as x86_64 host programs upstream. Symbol files
# serve crash reports, not the running emulator, so stand-ins that accept the same calls are used.
cat > "$stubs/dump_syms" <<'STUB'
#!/bin/sh
while [ $# -gt 0 ]; do case "$1" in -*) shift ;; *) file=$1; shift ;; esac; done
echo "MODULE Linux aarch64 0000000000000000000000000000000000 ${file##*/}"
exit 0
STUB
printf '#!/bin/sh\nexit 0\n' > "$stubs/sym_upload"
chmod +x "$stubs/dump_syms" "$stubs/sym_upload"

echo "Adjusting the upstream build for this host"
python3 - "$q" "$TAKU_ARM64_SRC" "${tool[cmake]}" "${tool[ctest]}" "${tool[cpack]}" \
    "${tool[ninja]}" "${tool[python3]}" <<'PATCH'
import os, sys

q, src = sys.argv[1], sys.argv[2]
cmake, ctest, cpack, ninja, python3 = sys.argv[3:8]


def replace_once(path, old, new):
    text = open(path).read()
    if new in text:
        return
    if text.count(old) != 1:
        raise SystemExit('expected exactly one match in %s: %r' % (path, old))
    open(path, 'w').write(text.replace(old, new))


def relink(link, target):
    # Replace an x86_64-only program of the source tree with a link to one on this host.
    if os.path.lexists(link) and not os.path.islink(link):
        os.remove(link)
    if not os.path.lexists(link):
        os.symlink(target, link)


# The toolchain generator wraps a cross compiler for this target. Let it use the wrappers above and
# this host's C++ runtime library.
generator = os.path.join(q, 'android', 'scripts', 'unix', 'gen-android-sdk-toolchain.sh')
replace_once(generator, '    DST_PREFIX=/usr/bin/aarch64-linux-gnu-\n',
             '    DST_PREFIX=${AEMU_AARCH64_TOOL_PREFIX-/usr/bin/aarch64-linux-gnu-}\n')
replace_once(generator,
             '            printf "%s\\n" "/usr/aarch64-linux-gnu/lib/libstdc++.so.6"\n',
             '            printf "%s\\n" "${AEMU_AARCH64_LIBSTDCXX-/usr/aarch64-linux-gnu/lib/libstdc++.so.6}"\n')

# On an ARM64 Linux host the build must take its host tools, such as the Qt code generators, from
# the ARM64 packages instead of the x86_64 ones.
replace_once(os.path.join(q, 'android', 'build', 'cmake', 'toolchain.cmake'),
             '  elseif(UNIX)\n    set(${RET_VAL} "linux-x86_64" PARENT_SCOPE)\n',
             '  elseif(UNIX)\n'
             '    execute_process(COMMAND uname -m OUTPUT_VARIABLE CPU_ARCH OUTPUT_STRIP_TRAILING_WHITESPACE)\n'
             '    if(CPU_ARCH MATCHES "^(aarch64|arm64)$")\n'
             '      set(${RET_VAL} "linux-aarch64" PARENT_SCOPE)\n'
             '    else()\n'
             '      set(${RET_VAL} "linux-x86_64" PARENT_SCOPE)\n'
             '    endif()\n')

# std::this_thread::sleep_for is used without including <thread>, which the usual compiler accepts
# because its C++ library includes it indirectly.
snapshotter = os.path.join(q, 'android', 'android-emu', 'android', 'snapshot', 'Snapshotter.cpp')
text = open(snapshotter).read()
if '#include <thread>' not in text:
    marker = '#include "aemu/base/Stopwatch.h"\n'
    if text.count(marker) != 1:
        raise SystemExit('unexpected content in Snapshotter.cpp')
    open(snapshotter, 'w').write(text.replace(marker, '#include <thread>\n' + marker))

# Build tools that the source tree ships for x86_64 hosts only.
prebuilts = os.path.join(src, 'prebuilts')
for name, target in (('cmake', cmake), ('ctest', ctest), ('cpack', cpack), ('ccmake', cmake), ('cmake-gui', cmake)):
    relink(os.path.join(prebuilts, 'cmake', 'linux-x86', 'bin', name), target)
relink(os.path.join(prebuilts, 'ninja', 'linux-x86', 'ninja'), ninja)
relink(os.path.join(prebuilts, 'python', 'linux-x86', 'bin', 'python3'), python3)
depot_tools = os.path.join(q, 'android', 'third_party', 'chromium', 'depot_tools')
for name in ('ninja', 'ninja-linux64'):
    relink(os.path.join(depot_tools, name), ninja)
PATCH
[ $? -eq 0 ] || { echo "Could not adjust the upstream build for this host." >&2; exit 1; }

libstdcxx=$("${tool[g++]}" -print-file-name=libstdc++.so.6)
export AEMU_AARCH64_TOOL_PREFIX="$native/aarch64-linux-gnu-"
case "$libstdcxx" in
    /*) export AEMU_AARCH64_LIBSTDCXX="$libstdcxx" ;;
esac
export CMAKE_BUILD_PARALLEL_LEVEL="$jobs"

cd "$q"
run_step() {   # log name, build step, extra arguments...
    local step=$1 task=$2
    shift 2
    local log=$TAKU_ARM64_LOGS/emulator-$step.log
    python3 android/build/python/cmake.py --target linux_aarch64 --out "$out" --task "$task" "$@" > "$log" 2>&1
    local code=$?
    echo "[$step] exit $code (log: $log)"
    if [ "$code" -ne 0 ]; then
        grep -E ' error:|FAILED:|CMake Error|ninja: build stopped' "$log" | head -n 20 | cut -c1-220
        return 1
    fi
}

if [ "${CLEAN:-0}" = 1 ]; then run_step clean Clean || exit 1; fi
run_step configure Configure --verbose || exit 1
echo "Compiling with up to $jobs parallel jobs"
run_step compile Compile || exit 1
run_step distribution Distribution --dist "$TAKU_ARM64_BUILD/dist" || exit 1

echo "Emulator built: $out/distribution/emulator"
echo "Run install-emulator.sh to install it into $TAKU_ARM64_DIR/emulator"
