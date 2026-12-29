# Makefile — Arch-family Live base build orchestrator (archiso toolchain)
SHELL         := /usr/bin/env bash
.DEFAULT_GOAL := current

# Host packages. We drive the archiso building blocks (pacstrap, mkinitcpio,
# mksquashfs, xorriso) directly so the two-stage chroot -> iso workflow stays
# identical to fedora-Mini / Ubuntu-Mini. mkarchiso is a one-shot tool and
# cannot hand back a customizable rootfs, so it is intentionally not used.
DEPS := \
  bash \
  coreutils \
  pacman \
  archiso \
  mkinitcpio \
  squashfs-tools \
  xorriso \
  syslinux \
  grub \
  dosfstools \
  mtools \
  libnewt \
  wget

TARGET_DISTRO ?= $(shell bash -c 'source ./args.sh; printf "%s\n" "$$TARGET_DISTRO"')
TARGET_ARCH ?= $(shell env -u TARGET_ARCH bash -c 'source ./args.sh; printf "%s\n" "$$TARGET_ARCH"')

.PHONY: current clean bootstrap menuconfig customize cfg fix-perms chroot iso help

fix-perms:
	@echo "[MAKE] Restoring executable permissions and Unix line endings..."
	@sed -i 's/\r$$//' ./*.sh test/*.sh mods/*.sh mods/*/install.sh profiles/*/*.sh \
	  profiles/*/packages.* profiles/*/bootstrap_packages.* \
	  profiles/*/*.conf profiles/*/airootfs/etc/*.conf \
	  profiles/*/airootfs/etc/mkinitcpio.d/*.preset \
	  calamares/install.sh calamares/scripts/* calamares/settings.conf \
	  calamares/modules/*.conf calamares/branding/arch-mini/* 2>/dev/null || true
	@chmod +x ./*.sh test/*.sh mods/*.sh mods/*/install.sh profiles/*/*.sh \
	  calamares/install.sh calamares/scripts/* 2>/dev/null || true

help:
	@echo "Usage:"
	@echo "  make          (or make current)   Build current Arch base + ISO"
	@echo "  make customize (or make cfg)      Set name, version, distro and profile (TUI)"
	@echo "  make fix-perms                    Restore executable bits and Unix line endings"
	@echo "  make menuconfig                   Configure build options (TUI)"
	@echo "  make clean                        Remove build artifacts (keeps pacman cache)"
	@echo "  make bootstrap                    Validate environment and deps"
	@echo "  make chroot                       Enter Live chroot (build rootfs first if missing); no ISO"
	@echo "  make iso                          Repack rootfs into squashfs + ISO after customization"

bootstrap: fix-perms
	@if [ "$$(id -u)" -eq 0 ]; then \
	  echo "Error: Do not run as root"; \
	  exit 1; \
	fi
	@os_id=""; \
	if [ -r /etc/os-release ]; then \
	  os_id="$$( . /etc/os-release; printf '%s' "$${ID:-}" )"; \
	fi; \
	case "$$os_id" in \
	  arch|manjaro) ;; \
	  *) \
	    message="Unsupported OS: $${os_id:-unknown}\n\nThis builder uses pacstrap, mkinitcpio and archiso profiles. Supported:\n  Arch Linux, Manjaro.\n\nDetected ID: $${os_id:-unknown}\n\nRun this on an Arch-family host."; \
	    if command -v whiptail >/dev/null 2>&1; then \
	      . ./shared.sh; \
	      whiptail --title "Unsupported OS" --msgbox "$$message" 12 72 2>/dev/null || true; \
	    fi; \
	    printf '%b\n' "$$message" >&2; \
	    exit 1 ;; \
	esac
	@missing="" ; \
	for pkg in $(DEPS); do \
	  if ! pacman -Qi $$pkg >/dev/null 2>&1; then \
	    missing="$$missing $$pkg"; \
	  fi; \
	done; \
	if [ -n "$$missing" ]; then \
	  echo "Missing packages:$$missing"; \
	  echo "Installing missing dependencies..."; \
	  sudo pacman -S --noconfirm --needed $$missing; \
	else \
	  echo "[MAKE] All required packages are already installed."; \
	fi

menuconfig: fix-perms
	@bash ./menuconfig.sh

customize: fix-perms
	@bash ./customize.sh

# Short alias for customize
cfg: customize

current: bootstrap
	@echo "[MAKE] Building minimal Arch base..."
	@bash ./build.sh

chroot: fix-perms
	@bash ./build.sh --chroot

iso: fix-perms
	@bash ./build.sh --iso

clean: fix-perms
	@echo "[MAKE] Cleaning build artifacts..."
	@bash ./clean_all.sh
	@echo "[MAKE] Clean complete."
