#!/bin/bash
# Shared settings for building the Android Emulator on an ARM64 Linux host.
# Source this file from the other scripts; do not run it.
#
# TAKU_ARM64_DIR  Working directory for everything these scripts download or create. It defaults to
#                 $HOME/taku-os-arm64. The scripts keep their home and temporary files inside it as
#                 well, so nothing is written outside it.

TAKU_ARM64_DIR=${TAKU_ARM64_DIR:-"$HOME/taku-os-arm64"}

TAKU_ARM64_SRC="$TAKU_ARM64_DIR/emulator-src"       # Android Emulator source checkout
TAKU_ARM64_BUILD="$TAKU_ARM64_DIR/build"            # build output
TAKU_ARM64_LOGS="$TAKU_ARM64_DIR/logs"
TAKU_ARM64_TOOLCHAIN="$TAKU_ARM64_DIR/toolchain"     # compiler wrappers and stand-ins
TAKU_ARM64_LIBS="$TAKU_ARM64_DIR/libs"              # host libraries that are not installed system-wide
export TAKU_ARM64_DIR TAKU_ARM64_SRC TAKU_ARM64_BUILD TAKU_ARM64_LOGS TAKU_ARM64_TOOLCHAIN TAKU_ARM64_LIBS

# The build, the repository tool and the emulator all write into their home or temporary directory.
# Pointing those at the working directory keeps a shared server untouched.
export HOME="$TAKU_ARM64_DIR/home"
export TMPDIR="$TAKU_ARM64_DIR/tmp"
export ANDROID_TMP="$TAKU_ARM64_DIR/tmp"
