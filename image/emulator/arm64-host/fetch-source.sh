#!/bin/bash
# Downloads the Android Emulator source into $TAKU_ARM64_DIR/emulator-src.
#
# The emulator's own development branch (emu-master-dev) is used, because the Android SDK does not
# publish an emulator for ARM64 Linux hosts. Only what is needed to build the emulator for such a
# host is fetched: the prebuilt toolchains for other systems and the test system images, which make
# up about 150 GB, are left out.
#
# Optional settings:
#   TAKU_AOSP_MIRROR        URL prefix that serves the same repositories as
#                           https://android.googlesource.com/, with a trailing slash, for example
#                           https://mirrors.tuna.tsinghua.edu.cn/git/AOSP/
#   TAKU_REPO_LAUNCHER_URL  where to download the `repo` launcher script from
#   TAKU_REPO_URL           repository the launcher updates itself from. When a mirror is used it
#                           must be reachable without going through the source server, for example
#                           https://mirrors.tuna.tsinghua.edu.cn/git/git-repo
#   TAKU_FETCH_JOBS         number of parallel downloads (default 8)
set -euo pipefail
. "$(dirname "$0")/settings.sh"

mirror=${TAKU_AOSP_MIRROR:-}
launcher_url=${TAKU_REPO_LAUNCHER_URL:-https://storage.googleapis.com/git-repo-downloads/repo}
repo_url=${TAKU_REPO_URL:-https://gerrit.googlesource.com/git-repo}
jobs=${TAKU_FETCH_JOBS:-8}

if [ "$(uname -m)" != aarch64 ]; then
    echo "These scripts build the emulator for ARM64 Linux hosts and must run on such a host." >&2
    exit 1
fi

mkdir -p "$TAKU_ARM64_DIR/tools" "$TAKU_ARM64_SRC" "$TAKU_ARM64_LOGS"
launcher=$TAKU_ARM64_DIR/tools/repo
if [ ! -x "$launcher" ]; then
    curl -fsSL --retry 3 -o "$launcher" "$launcher_url"
    chmod +x "$launcher"
fi

# With a mirror, every repository address of the source server is rewritten to the mirror. The
# rewrite is passed to the repository tool as a configuration entry in the environment, so nothing
# is stored in the global Git configuration.
git_config=()
init_extra=()
if [ -n "$mirror" ]; then
    git_config=(GIT_CONFIG_COUNT=1
        "GIT_CONFIG_KEY_0=url.${mirror}.insteadOf"
        "GIT_CONFIG_VALUE_0=https://android.googlesource.com/")
    manifest_url="${mirror}platform/manifest"
    # The launcher's own integrity check compares against a signature hosted by the source server.
    init_extra=(--no-repo-verify)
else
    manifest_url=https://android.googlesource.com/platform/manifest
fi

cd "$TAKU_ARM64_SRC"
if [ ! -d .repo/manifests ]; then
    env "${git_config[@]}" python3 "$launcher" init -u "$manifest_url" -b emu-master-dev --depth=1 \
        --no-clone-bundle --repo-url "$repo_url" "${init_extra[@]}" </dev/null
fi

# Projects that a build for an ARM64 Linux host does not use.
mkdir -p .repo/local_manifests
skip=.repo/local_manifests/skip-unneeded.xml
if [ ! -f "$skip" ]; then
    cat > "$skip" <<'XML'
<manifest>
  <remove-project name="platform/prebuilts/android-emulator-build/system-images" />
  <remove-project name="platform/prebuilts/clang/host/linux-x86" />
  <remove-project name="platform/prebuilts/bazel/windows-x86_64" />
  <remove-project name="platform/prebuilts/clang/host/windows-x86" />
  <remove-project name="platform/prebuilts/cmake/windows-x86" />
  <remove-project name="platform/prebuilts/python/windows-x86" />
  <remove-project name="platform/prebuilts/bazel/darwin-x86_64" />
  <remove-project name="platform/prebuilts/ninja/darwin-x86" />
  <remove-project name="platform/prebuilts/cmake/darwin-x86" />
  <remove-project name="platform/prebuilts/clang/host/darwin-x86" />
  <remove-project name="platform/prebuilts/python/darwin-x86" />
</manifest>
XML
fi

# A transfer through a mirror or a proxy can be cut; give the sync a few attempts before giving up.
for attempt in 1 2 3; do
    echo "[$attempt] syncing the emulator source"
    if env "${git_config[@]}" python3 "$launcher" sync -c -j"$jobs" --no-tags </dev/null; then
        break
    fi
    if [ "$attempt" = 3 ]; then
        echo "Could not finish downloading the emulator source." >&2
        exit 1
    fi
    sleep 20
done

test -f external/qemu/android/build/python/cmake.py
echo "Emulator source ready in $TAKU_ARM64_SRC ($(du -sh "$TAKU_ARM64_SRC" | cut -f1))"
