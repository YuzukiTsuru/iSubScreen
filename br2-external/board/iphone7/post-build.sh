#!/bin/sh
# SPDX-License-Identifier: MIT
set -eu

TARGET_DIR=${1:?usage: post-build.sh TARGET_DIR}

chmod 0755 "$TARGET_DIR/etc/init.d/S99usbdisp"
chmod 0755 "$TARGET_DIR/usr/local/bin/usbdisp-debug"
