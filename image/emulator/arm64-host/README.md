# Emulator for ARM64 Linux hosts

Google publishes the Android Emulator for x86_64 Linux, Apple Silicon and Windows, but not for
ARM64 Linux hosts. The scripts in this directory build it on an ARM64 Linux host from the emulator's
own source, so that the ARM64 Taku OS emulator image can run with KVM on an ARM64 server. Until now
the image could only run on an Apple Silicon Mac.

## What is verified

All of this was done on one host: openEuler 24.03 LTS-SP3 for aarch64 (Kunpeng 920, GCC 12.3.1,
CMake 3.27.9, Ninja 1.11.1, Python 3.11), on 2026-12-30 and 2026-12-31.

- **Building the emulator works.** With 160 parallel jobs the configure, compile and packaging steps
  took about 5 minutes.
- **The built programs run.** The emulator reports `Android emulator version 35.6.3.0`, and its
  acceleration check reports that KVM is installed and usable.
- **The emulator runs without a window.** Started with `start-emulator.sh`, it reads the image and
  the device configuration, keeps running, and opens its console and adb ports. Android Debug Bridge
  reaches it through an SSH tunnel and reports the device properties of the image.
- **A Taku OS image boots to completion.** With the nightly build of 2026-12-27 (Taku OS 1.4.4,
  build `20261227181246`), Android finished booting in under a minute. The setup wizard ran through
  to the Taku home screen, and the broker, display, model gateway and other Taku services were
  running. The screen was shown and operated from a Windows computer with `windows-display.ps1`.
- **Not every image boots.** With the nightly build of 2026-12-29 (Taku OS 1.4.5), Android starts,
  but its system service crashes again and again during startup because the system asks for a
  feature flag that the image does not define
  (`android.security.aapm_feature_disable_insecure_wifi_autojoin`). The boot never finishes. The
  error is raised by the Android system service itself, which points to a defect of that image rather
  than of the emulator; the same image has not been run elsewhere to confirm this.
- **Not verified:** the agent features of Taku OS, which need a model account that only the owner
  of the device can sign in to.

## Requirements

- An ARM64 Linux host where your account can use `/dev/kvm`.
- GCC and G++, binutils, CMake, Ninja, Python 3, Git and `curl`. For `fetch-host-libs.sh` on an
  RPM-based system, also `rpm2cpio` and `cpio`.
- About 95 GB of free disk: 59 GB for the source, 34 GB for the build output and 1.2 GB for the
  installed emulator.
- Access to `android.googlesource.com`, or a mirror of it.

## Build, install and start

```sh
git clone https://github.com/Taku-OS/taku-os.git
cd taku-os/image/emulator/arm64-host
bash fetch-source.sh
bash fetch-host-libs.sh
bash build-emulator.sh
bash install-emulator.sh
```

Extract a Taku OS ARM64 emulator archive so that `images.json` and `images/` are in
`$TAKU_ARM64_DIR/taku-emu`, then start the emulator in the background:

```sh
nohup bash start-emulator.sh > "$TAKU_ARM64_DIR/logs/emulator.log" 2>&1 &
```

The emulator listens on the local host only: port 5580 for its console and port 5581 for Android
Debug Bridge. From another computer, forward the adb port and connect:

```sh
ssh -N -L 5581:127.0.0.1:5581 user@host          # keep this running in a second terminal
adb connect 127.0.0.1:5581
adb -s 127.0.0.1:5581 shell getprop sys.boot_completed
```

To stop the emulator, end the process named `qemu-system-aarch64-headless` on the host.

On a Windows computer, `windows-display.ps1` opens the tunnel, connects adb and shows the screen of
the emulator in a window that keyboard and mouse can control. It needs `adb` and `scrcpy`:

```powershell
.\windows-display.ps1 -Target user@host -WithAudio -Adb C:\platform-tools\adb.exe -Scrcpy C:\scrcpy\scrcpy.exe
```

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
| `TAKU_IMAGES_DIR` | `$TAKU_ARM64_DIR/taku-emu` | Directory of the extracted emulator archive. |
| `TAKU_AVD_NAME` | `TakuOS_ARM64` | Name of the virtual device. Its data stays between starts. |
| `TAKU_CONSOLE_PORT` | `5580` | Console port of the emulator; the adb port is the next one. |
| `TAKU_CORES` | `16` | Processor cores of a new virtual device, from 2 to 16. |
| `TAKU_RAM_MB` | `16384` | Memory of a new virtual device in MiB, from 2048 to 16384. |
| `TAKU_GPU` | `swiftshader_indirect` | Graphics mode. The default renders in software, which needs no graphics card. |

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

The script also fetches the `jemalloc` memory allocator, which `start-emulator.sh` needs on hosts
described under `install-emulator.sh`.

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

The script also finds out whether the host lets a program run code that it places in memory from the
standard allocator. It compiles a small program that tries exactly that and stores the answer in
`emulator/heap-code-policy.txt`. The host used for verification, which runs SELinux in enforcing
mode, forbids this.

### `start-emulator.sh`

Starts the engine that the emulator uses for runs without a window. It verifies the image against
its receipt and writes the configuration of a new virtual device with the functions of the upstream
launcher, `start.py`. The launcher itself is not used to start, because the window program of this
emulator build does not run through on a host without a display.

The graphics library of the emulator generates code while it runs and keeps that code in memory
from the standard allocator. On a host that forbids running code from such memory, the emulator
crashes with a segmentation fault while it sets up its display. On these hosts the script loads the
`jemalloc` allocator ahead of the emulator, which takes its memory as separate mappings that the
policy does allow. No system setting is changed for this.

## Differences from an official emulator package

- The version is reported as `35.6.3.0 (build_id standalone-0)`.
- No crash symbol files are produced.
- Two options of more recent official emulators are missing: `-crash-report-mode` and `-tmp-dir`.
  The temporary directory follows the `ANDROID_TMP` environment variable instead, and
  `settings.sh` points that variable inside `TAKU_ARM64_DIR`.
- Graphics libraries for Vulkan are not part of the build. The emulator reports that it disables
  Vulkan support and continues with OpenGL ES.
