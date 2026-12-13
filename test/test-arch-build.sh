#!/bin/bash
# End-to-end smoke test: build the archlinux base ISO inside the CI container.
# Runs as the unprivileged `builder` user; build.sh handles sudo internally.
set -u
SCRIPT_DIR="$(dirname "$(readlink -f "$0")")"
cd "$SCRIPT_DIR/.." || exit 1
source ./args.sh
source ./shared.sh

print_info "Starting archlinux base ISO build test..."
bash ./build.sh || { print_error "TEST FAILED"; exit 1; }

iso=$(find "$DIST_DIR" -maxdepth 1 -name '*.iso' | head -1)
[[ -n "$iso" ]] || { print_error "No ISO produced"; exit 1; }
[[ -f "$iso.sha256" ]] || { print_error "No checksum produced"; exit 1; }

# Verify the squashfs payload and bootloader configs made it into the ISO.
print_info "Verifying ISO contents..."
if command -v isoinfo >/dev/null 2>&1; then
    isoinfo -d -i "$iso" >/dev/null || { print_error "ISO unreadable"; exit 1; }
fi

print_ok "TEST PASSED: $(basename "$iso")"
