# Emulator for ARM64 Linux hosts

Google publishes the Android Emulator for x86_64 Linux, Apple Silicon and Windows, but not for
ARM64 Linux hosts. The scripts in this directory build it on an ARM64 Linux host from the emulator's
own source. The ARM64 Taku OS emulator image can then run with KVM on an ARM64 server, where the
officially supported hosts are Apple Silicon Macs and ARM64 Linux machines.

## What is verified

- **Building the emulator works.** It was built on 2026-12-30 on openEuler 24.03 LTS-SP3 for aarch64
  (Kunpeng 920, GCC 12.3.1, CMake 3.27.9, Ninja 1.11.1, Python 3.11). With 160 parallel jobs the
  configure, compile and packaging steps took about 5 minutes.
- **The built programs run on that host.** The emulator reports `Android emulator version 35.6.3.0`
  and its acceleration check reports that KVM is installed and usable.
- **Starting a system image is not verified.** Started without a window, the emulator built this
  way reads the image and the device configuration, then exits with a segmentation fault while it
  sets up its display. Until that is solved, run images that must work on an Apple Silicon Mac or
  on an x86_64 host.

## Requirements

- An ARM64 Linux host where your account can use `/dev/kvm`.
- GCC and G++, binutils, CMake, Ninja, Python 3, Git and `curl`. For `fetch-host-libs.sh` on an
  RPM-based system, also `rpm2cpio` and `cpio`.
- About 95 GB of free disk: 59 GB for the source, 34 GB for the build output and 1.2 GB for the
  installed emulator.
- Access to `android.googlesource.com`, or a mirror of it.

## Build and install

```sh
git clone https://github.com/Taku-OS/taku-os.git
cd taku-os/image/emulator/arm64-host
bash fetch-source.sh
bash fetch-host-libs.sh      # only when the X11 development files are not installed
bash build-emulator.sh
bash install-emulator.sh
```

`install-emulator.sh` installs the emulator into `$TAKU_ARM64_DIR/emulator`. The directory has the
layout of an official emulator package: `emulator` is the program with a window,
`qemu/linux-aarch64/qemu-system-aarch64-headless` is the engine used for starts without a window, and
`lib64` holds the libraries both need.

With a mirror of the Android sources, which avoids going through the source server:

```sh
TAKU_AOSP_MIRROR=https://mirrors.tuna.tsinghua.edu.cn/git/AOSP/ \
TAKU_REPO_URL=https://mirrors.tuna.tsinghua.edu.cn/git/git-repo bash fetch-source.sh
```

## Settings

All scripts read their settings from the environment.

| Variable | Default | Purpose |
| --- | --- | --- |
| `TAKU_ARM64_DIR` | `$HOME/taku-os-arm64` | Directory for everything the scripts download or create. The scripts also keep their home and temporary files inside it, so nothing is written elsewhere. |
| `TAKU_AOSP_MIRROR` | none | URL prefix that mirrors `https://android.googlesource.com/`, with a trailing slash. |
| `TAKU_REPO_URL` | `https://gerrit.googlesource.com/git-repo` | Repository the `repo` tool updates itself from. |
| `TAKU_REPO_LAUNCHER_URL` | `https://storage.googleapis.com/git-repo-downloads/repo` | Where the `repo` launcher script is downloaded from. |
| `TAKU_FETCH_JOBS` | `8` | Parallel downloads of the emulator source. |
| `TAKU_ARM64_RPM_REPO` | `https://repo.openeuler.org/openEuler-24.03-LTS-SP3` | openEuler repository used by `fetch-host-libs.sh`. |
| `BUILD_JOBS` | one per processor | Parallel compile jobs. |
| `CLEAN` | not set | Set to `1` to delete the previous build output before building. |

## What the scripts do

### `fetch-source.sh`

Downloads the `emu-master-dev` branch of the emulator with the `repo` tool. A local manifest leaves
out the prebuilt toolchains for other systems and the test system images, which a build for an ARM64
Linux host does not use. Without them the source checkout is 59 GB.

### `fetch-host-libs.sh`

The build needs the development files of the X11 libraries and the sound library. When they are not
installed on the host, this script downloads the matching packages of an openEuler 24.03 repository
for aarch64 and unpacks them under `$TAKU_ARM64_DIR/libs/sysroot`. It does not install anything
system-wide and does not need root. On other systems, install the packages with the system package
manager instead.

### `build-emulator.sh`

The upstream build assumes an x86_64 host with a cross compiler. To build on the ARM64 host itself,
the script makes these changes in the source checkout under `$TAKU_ARM64_DIR`:

- **Compiler.** The toolchain generator of the emulator wraps programs named like a cross compiler
  (`aarch64-linux-gnu-g++` and similar). The script lets the generator take these programs from a
  directory of its own and fills that directory with wrappers for the host's GCC, G++ and binutils.
  The Qt package and the other prebuilt libraries for this target are built for GCC's C++ library,
  so GCC is the matching compiler here.
- **Host tools.** The source tree ships CMake, Ninja, Python and the Ninja of the bundled developer
  tools as x86_64 programs. The script replaces them with links to the programs installed on the
  host.
- **Host type.** The build script that decides which host it runs on always answered "x86_64 Linux".
  The script teaches it to recognise an ARM64 Linux host, so the build takes its host tools, such as
  the Qt code generators, from the ARM64 packages.
- **One source file.** `Snapshotter.cpp` uses `std::this_thread::sleep_for` without including
  `<thread>`. The script adds the include.
- **Crash report tools.** Breakpad's symbol dumper and uploader exist in the source tree only for
  x86_64 hosts. The script puts stand-ins that accept the same calls first on the path. The build
  then completes without symbol files, which are used for crash reports only.

### `install-emulator.sh`

Copies the built emulator into `$TAKU_ARM64_DIR/emulator`. The engine used for starts without a
window needs no Qt; the program with the window needs the Qt libraries of the source tree, which the
build does not copy, so the script adds them to `lib64`.

## Differences from an official emulator package

- The version is reported as `35.6.3.0 (build_id standalone-0)`.
- No crash symbol files are produced.
- Two options of more recent official emulators are missing: `-crash-report-mode` and `-tmp-dir`.
  The temporary directory follows the `ANDROID_TMP` environment variable instead, and
  `settings.sh` points that variable inside `TAKU_ARM64_DIR`.
