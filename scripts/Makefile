COLOUR_GREEN=\n\033[0;32m
COLOUR_RED=\033[0;31m
COLOUR_BLUE=\033[0;34m
END_COLOUR=\033[0m\n

.DEFAULT_GOAL := image

red:=$(shell tput setaf 1)
blue:=$(shell tput setaf 4)
reset:=$(shell tput sgr0)

BUILDDIR ?= /build
ROOTFS ?= /rootfs
CONFIG_ROOT ?= /configs
COMPONENTS_ROOT ?= /workspace/components
OUTPUT_DIR ?= /output
VERSION_FILE ?= /workspace/versions.env
DEBIAN_MIRROR ?= https://deb.debian.org/debian
APT_HTTP_PROXY ?=
APT_HTTPS_PROXY ?=

include $(VERSION_FILE)

BUILDDIR := $(patsubst %/,%,$(BUILDDIR))
ROOTFS := $(patsubst %/,%,$(ROOTFS))
# 1 = reuse the cached debootstrap tarball when its key still matches.
ROOTFS_CACHE ?= 1
CROSS_COMPILE ?= /host-tools/gcc/riscv64-linux-musl-x86_64/bin/riscv64-unknown-linux-musl-
RTOS_CROSS_COMPILE ?= /host-tools/gcc/riscv64-elf-x86_64/bin/riscv64-unknown-elf-
HOST_TOOLS ?= /host-tools
SDK_CACHE ?= $(BUILDDIR)/sdk-cache
OFFLINE ?= 0
OFFLINE_CACHE ?= /offline-cache

ifeq ($(OFFLINE),1)
git-source = $(OFFLINE_CACHE)/git/$(notdir $(patsubst %.git,%,$(1))).git
else
git-source = $(1)
endif

DEB_ARCH = riscv64

GIT_CLONE_OPTS = --shallow-since=2020-03-12

ifndef BOARD
$(error $(red)BOARD is not set$(reset))
endif

PLAN_TOOL ?= /workspace/scripts/ci/plan.py
VALIDATE_TOOL ?= /workspace/scripts/ci/validate.py
ENABLE_MEDIA_STACK ?= 0
ENABLE_GUIDANCE_FW ?= 0
ENABLE_LOCAL_PINMUX ?= 0
ENABLE_WIFI ?= 0
USE_VENDOR_APT ?= 1

BOARD_CHAIN := $(shell python3 $(PLAN_TOOL) --config-root $(CONFIG_ROOT) board-chain --board $(BOARD) --order precedence 2>/dev/null)
ifeq ($(strip $(BOARD_CHAIN)),)
$(error $(red)Board $(BOARD) is not supported$(reset))
endif
BOARD_SETTINGS := $(shell python3 $(PLAN_TOOL) --config-root $(CONFIG_ROOT) settings --board $(BOARD))

include $(CONFIG_ROOT)/settings.mk
include $(BOARD_SETTINGS)

FSBL_CHIP ?= $(CHIP)

# The vendor apt key signs the sophgo repo: prepare-rootfs.sh hands it to mmdebstrap as
# `signed-by`, and image-customize-stamp copies the very same file into the chroot for
# setup_rootfs.sh to install as /etc/apt/keyrings/sophgo.asc.  It is a target of its own
# because neither consumer can be relied on to run: a warm rootfs cache restores a
# tarball and skips prepare-rootfs.sh entirely, and an existing image-prepare-stamp skips
# it too.  When only that script fetched the key, both cases ended in `cp: cannot stat
# .../public-key.asc` -- four CI boards failed at once, with the downloaded key sitting
# unused in the cache directory it had been written to.  Declared here, after the board
# settings, because USE_VENDOR_APT is one of them.
# vendor key 给 sophgo 源签名：prepare-rootfs.sh 把它作为 signed-by 传给 mmdebstrap，
# image-customize-stamp 又把同一个文件拷进 chroot，由 setup_rootfs.sh 装成
# /etc/apt/keyrings/sophgo.asc。它必须是独立的目标：两个使用方都不能保证会跑——rootfs
# 缓存命中时 prepare-rootfs.sh 整个被跳过，image-prepare-stamp 已存在时也一样。key 只由
# 该脚本下载时，这两种情况都以 `cp: cannot stat .../public-key.asc` 收场（CI 里一次挂四个
# 板子，而 key 明明已经下到缓存目录里了）。放在板子设置之后，因为 USE_VENDOR_APT 就是其中
# 一项。
ROOTFS_CACHE_DIR ?= $(BUILDDIR)/rootfs-cache
ifeq ($(OFFLINE),1)
VENDOR_APT_KEY ?= $(OFFLINE_CACHE)/downloads/public-key.asc
else
VENDOR_APT_KEY ?= $(ROOTFS_CACHE_DIR)/public-key.asc
endif
# maixcam turns the vendor repo off and never needs the key at all.
VENDOR_APT_KEY_TARGET := $(if $(filter 1,$(USE_VENDOR_APT)),$(VENDOR_APT_KEY))

resolve-board-file = $(shell python3 $(PLAN_TOOL) --config-root $(CONFIG_ROOT) resolve --board $(BOARD) --path $(1))
board-patches = $(shell python3 $(PLAN_TOOL) --config-root $(CONFIG_ROOT) patches --board $(BOARD) --component $(1))

BOARD_LINUX_DEFCONFIG := $(call resolve-board-file,linux/defconfig)
BOARD_MEMMAP := $(call resolve-board-file,memmap.py)
BOARD_UBOOT_DEFCONFIG := $(call resolve-board-file,u-boot/defconfig)
BOARD_UBOOT_HEADER := $(call resolve-board-file,u-boot/cvitek.h)
BOARD_UBOOT_INIT := $(call resolve-board-file,u-boot/cvi_board_init.c)
BOARD_PARTITION_FILE := $(call resolve-board-file,$(PARTITION_FILE))
BOARD_DTS_DIR := $(shell python3 $(PLAN_TOOL) --config-root $(CONFIG_ROOT) resolve-dir --board $(BOARD) --path dts)
BOARD_DTS_FILES := $(wildcard $(BOARD_DTS_DIR)/*)
BOARD_DTS_SOURCE := $(firstword $(filter %.dts,$(BOARD_DTS_FILES)))
BOARD_LINUX_DTB := $(patsubst %.dts,%.dtb,$(notdir $(BOARD_DTS_SOURCE)))
LINUX_PATCHES := $(call board-patches,linux)
OSDRV_PATCHES := $(call board-patches,osdrv)
MIDDLEWARE_PATCHES := $(call board-patches,middleware)
SENSOR_PATCHES := $(call board-patches,sensorsupportlist)
UBOOT_PATCHES := $(call board-patches,u-boot)
OPENSBI_PATCHES := $(call board-patches,opensbi)
FSBL_PATCHES := $(call board-patches,fsbl)

OSDRV_ENV = CHIP_ARCH=CV181X \
CVIARCH=CV181X \
SDK_VER=musl_riscv64 \
CROSS_COMPILE_MUSL_RISCV64=$(CROSS_COMPILE) \
CONFIG_ARCH=riscv \
CONFIG_CROSS_COMPILE_KERNEL="$(CROSS_COMPILE)" \
CONFIG_CP_EXT_WIRELESS=y

ifneq ($(findstring # CONFIG_FB is not set,$(shell cat $(BOARD_LINUX_DEFCONFIG) 2>/dev/null)),)
OSDRV_ENV += CONFIG_NO_FB=1
endif

SENSOR_ENV = CONFIG_SENSOR_GCORE_GC2083=y \
CONFIG_SENSOR_GCORE_GC4653=y \
CONFIG_SENSOR_OV_OS04A10=y \
CONFIG_SENSOR_OV_OV2685=y \
CONFIG_SENSOR_OV_OV5647=y \
CONFIG_SENSOR_SMS_SC035GS=y \
CONFIG_SENSOR_LONTIUM_LT6911=y \
$(SENSOR_ENV_EXTRA)

MIDDLEWARE_ENV = $(OSDRV_ENV) $(SENSOR_ENV)

KO_DIRS = drivers/i2c \
drivers/input/touchscreen \
drivers/mailbox \
drivers/media/usb/gspca \
drivers/net/usb \
drivers/net/wireless \
drivers/pwm \
drivers/remoteproc \
drivers/rtc \
drivers/spi \
drivers/video/backlight \
fs/efivarfs \
net/ipv4 \
net/wireless

include $(wildcard /builder/addons/*/addon.mk)

strip-quotes = $(subst ",,$(1))
_IMAGE_ADDITIONS = $(call strip-quotes,$(IMAGE_ADDITIONS)) \
	$(if $(filter 1,$(ENABLE_WIFI)),$(call strip-quotes,$(IMAGE_ADDITIONS_WIFI)))
addon-targets = $(addprefix $(BUILDDIR)/,$(addsuffix -stamp,$(_IMAGE_ADDITIONS)))
# 运行时包 + （可选）开发工具链 / WiFi 栈。ENABLE_DEV_TOOLS=1 只是把编译器和 -dev 包装回来，
# 平时不装：它们约占 rootfs 的 40%，而镜像大小直接决定每次刷写的时间；ENABLE_WIFI=1
# 时才装 NetworkManager/wpa_supplicant 及相关 addon，避免无 WiFi 开发板先装再 mask。
# Runtime packages plus, optionally, the toolchain or WiFi stack.  ENABLE_DEV_TOOLS=1
# puts the compiler and -dev packages back; ENABLE_WIFI=1 includes NetworkManager,
# wpa_supplicant and the WiFi addons instead of installing and masking them later.
_PACKAGES = $(call strip-quotes,$(PACKAGES)) \
	$(if $(filter 1,$(ENABLE_DEV_TOOLS)),$(call strip-quotes,$(PACKAGES_DEV))) \
	$(if $(filter 1,$(ENABLE_WIFI)),$(call strip-quotes,$(PACKAGES_WIFI)))

# C906L 启动策略：三件事在构建期定死，不再由“IMAGE_ADDITIONS 里有没有 rtos-fw”
# 反推 FSBL 输入，也不由 drop-in 里的 ExecStart 在运行时选。变量来自板级 settings.mk
# （configs/*/settings.mk），validate.py 再按设备树核对一遍。
# C906L boot policy, fixed at build time.  It used to be implicit in two places: adding
# the rtos-fw addon silently flipped the FSBL input, and the drop-in hardcoded which
# rtos-mode argument ran.  The values come from the board settings; validate.py re-checks
# them against the device tree.
GUIDANCE_FW_LOADER ?= remoteproc
RTOS_FW_ENABLED := $(if $(filter $(BUILDDIR)/rtos-fw-stamp,$(addon-targets)),1,0)

FSBL_BLCP_2ND_PATH := $(BUILDDIR)/fsbl/blank.bin
ifeq ($(RTOS_FW_ENABLED),1)
ifeq ($(filter $(GUIDANCE_FW_LOADER),remoteproc fsbl),)
$(error GUIDANCE_FW_LOADER='$(GUIDANCE_FW_LOADER)' must be one of remoteproc|fsbl)
endif
ifeq ($(GUIDANCE_FW_LOADER),fsbl)
# Debug variant only: the loader releases the core, so Linux must not write firmware or
# start it again -- rtos-mode attach brings up the vendor stack around a running core.
# 逃生门：FSBL 已经放核，Linux 只接上厂商栈；已知长时间运行会挂（见 README），
# 生产镜像不要用。
FSBL_RTOS_TARGET := $(BUILDDIR)/rtos-fw-build-stamp
FSBL_BLCP_2ND_PATH := $(COMPONENTS_ROOT)/rtos-fw/firmware/c906-mcu.bin
else
# The firmware artifact is still pinned and verified, but it is never handed to
# the FSBL: embedding it makes the FSBL release the C906L before U-Boot, and
# U-Boot plus the early kernel then race the firmware over the shared AXI DMA
# controller they both need.  cvitek_remoteproc loads the ELF and starts the
# core once Linux has finished booting instead.
FSBL_RTOS_TARGET := $(BUILDDIR)/rtos-fw-build-stamp
# An empty input leaves BLCP_2ND_RUNADDR at zero, and bl2_opt.c's
# load_blcp_2nd() reads a zero run address as "No C906L image" and returns
# without calling reset_c906l().  That is the point: the FSBL must not release
# the core, because U-Boot and the early kernel still own the shared DMA
# controller at that stage.
#
# Verified on the board, not just by reading the code: with this input the
# target boots to userspace, cvitek_remoteproc starts the core from
# /lib/firmware/c906-mcu.elf, the Linux doorbell is received, and the BMI088
# brings up.  Do not "fix" this into the non-empty blank.bin placeholder
# without re-measuring -- that variant packs the 0x8fe00000 run address and
# does release the core early, which is the behaviour being avoided here.
FSBL_BLCP_2ND_PATH := $(BUILDDIR)/fsbl/no-blcp-2nd.bin
endif
endif

MEDIA_IMAGE_TARGETS :=
ifeq ($(ENABLE_MEDIA_STACK),1)
MEDIA_IMAGE_TARGETS += $(BUILDDIR)/osdrv-package-stamp
MEDIA_IMAGE_TARGETS += $(BUILDDIR)/middleware-package-stamp
MEDIA_IMAGE_TARGETS += $(BUILDDIR)/vcodec-firmware-package-stamp
endif


$(info $(blue)Board: $(BOARD)$(reset))
$(info $(blue)Storage: $(STORAGE_TYPE)$(reset))
$(info $(blue)Image Addons: $(IMAGE_ADDITIONS)$(reset))
ifeq ($(RTOS_FW_ENABLED),1)
$(info $(blue)C906L boot: loader $(GUIDANCE_FW_LOADER), doorbell rtos_cmdqu (IRQ 101)$(reset))
endif
$(info $(blue)Packages: $(_PACKAGES)$(reset))

NPROCS := $(shell nproc)

PINMUX_SRC = $(BUILDDIR)/cvi-pinmux-cv181x
PINMUX_PKG = $(BUILDDIR)/package/cvi-pinmux-cv181x-$(PINMUX_VERSION)
PINMUX_CC = $(CROSS_COMPILE)gcc

ifeq ($(ENABLE_LOCAL_PINMUX),1)
LOCAL_PINMUX_TARGET = $(BUILDDIR)/cvi-pinmux-package-stamp
endif


define copy_header_action
	@cp -r $(BUILDDIR)/osdrv/interdrv/include/chip/cv181x/uapi/linux/* ${1}/linux/
	@cp -r $(BUILDDIR)/osdrv/interdrv/include/common/uapi/linux/* ${1}/linux/
	@cp $(BUILDDIR)/kernel/drivers/staging/android/uapi/ion.h ${1}/linux/
	@cp $(BUILDDIR)/kernel/drivers/staging/android/uapi/ion_cvitek.h ${1}/linux/
	@cp $(BUILDDIR)/kernel/include/uapi/linux/dma-buf.h ${1}/linux/
endef

define copy_ko_action
	@mkdir -p $(BUILDDIR)/osdrv/ko
	@for kodir in $(KO_DIRS); do \
		find ${1}/lib/modules -type f -path "*/kernel/$$kodir/*.ko" \
			-exec cp -f {} $(BUILDDIR)/osdrv/ko/ \; ; \
	done
endef

$(BUILDDIR)/linux-prepare-checkout-stamp:
	@echo "$(COLOUR_GREEN)Checking out Kernel for $(BOARD)$(END_COLOUR)"
	@mkdir -p $(BUILDDIR)
	@if [ "$(OFFLINE)" = 1 ] && [ -d "$(BUILDDIR)/kernel" ]; then echo "offline mode: reusing cached Kernel"; else test "$(OFFLINE)" != 1 || test -d "$(call git-source,$(LINUX_REPO))"; git clone -b $(LINUX_BRANCH) $(GIT_CLONE_OPTS) $(call git-source,$(LINUX_REPO)) $(BUILDDIR)/kernel; cd $(BUILDDIR)/kernel && git checkout $(LINUX_COMMIT); fi
	@touch $@

$(BUILDDIR)/linux-prepare-patch-stamp: $(BUILDDIR)/linux-prepare-checkout-stamp
	@echo "$(COLOUR_GREEN)Patching Kernel for $(BOARD)$(END_COLOUR)"
	@$(foreach file,$(LINUX_PATCHES),cd $(BUILDDIR)/kernel && git apply --ignore-whitespace $(file);)
	@if [ "$(ENABLE_GUIDANCE_FW)" = "1" ]; then \
		grep -Fq "firmware has no resource table; using mailbox-only mode" $(BUILDDIR)/kernel/drivers/remoteproc/cvitek_remoteproc.c; \
		grep -Fq "failed to %s C906L via SBI: %d" $(BUILDDIR)/kernel/drivers/remoteproc/cvitek_remoteproc.c; \
		grep -Fq "boot trace host sentinel at 0x%llx" $(BUILDDIR)/kernel/drivers/remoteproc/cvitek_remoteproc.c; \
		grep -Fq 'return "reply_posted"' $(BUILDDIR)/kernel/drivers/remoteproc/cvitek_remoteproc.c; \
		grep -Fq 'cvitek,boot-trace' $(BUILDDIR)/kernel/drivers/remoteproc/cvitek_remoteproc.c; \
		grep -Fq "C906L cannot be stopped without a power cycle; refusing stop" $(BUILDDIR)/kernel/drivers/remoteproc/cvitek_remoteproc.c; \
	fi
	@cp $(BOARD_LINUX_DEFCONFIG) $(BUILDDIR)/kernel/arch/riscv/configs/${BOARD}_defconfig
	@$(foreach file, $(wildcard $(CONFIG_ROOT)/common/dts/$(CHIP)/*), cp $(file) $(BUILDDIR)/kernel/arch/riscv/boot/dts/cvitek/;)
	@$(foreach file, $(wildcard $(CONFIG_ROOT)/common/dts/$(CHIP)_$(ARCH)/*), cp $(file) $(BUILDDIR)/kernel/arch/riscv/boot/dts/cvitek/;)
	@$(foreach file,$(BOARD_DTS_FILES),cp $(file) $(BUILDDIR)/kernel/arch/riscv/boot/dts/cvitek/;)
	@python3 /builder/python/mmap_conv.py --type h $(BOARD_MEMMAP) $(BUILDDIR)/kernel/arch/riscv/boot/dts/cvitek/cvi_board_memmap.h
	@touch $@

$(BUILDDIR)/linux-prepare-configure-stamp: $(BUILDDIR)/linux-prepare-patch-stamp
	@echo "$(COLOUR_GREEN)Configuring Kernel for $(BOARD)$(END_COLOUR)"
	@cd $(BUILDDIR)/kernel KDEB_SOURCENAME=linux-sophgo  && $(MAKE) -j$(NPROCS) O=$(BUILDDIR)/kernel/ ARCH=riscv CROSS_COMPILE="$(CROSS_COMPILE)" ${BOARD}_defconfig
	@$(eval LV=$(shell cd $(BUILDDIR)/kernel && git log -1 --format="%at" | xargs -I{} date -d @{} +-%Y%m%d-${KERNELREV}))
	@sed -i 's/CONFIG_LOCALVERSION=""/CONFIG_LOCALVERSION="$(LV)"/' $(BUILDDIR)/kernel/.config
	@touch $@

$(BUILDDIR)/linux-compile-stamp: $(BUILDDIR)/linux-prepare-configure-stamp
	@echo "$(COLOUR_GREEN)Building Kernel for $(BOARD)$(END_COLOUR)"
	@sed -i 's/packagename=linux-image.*/packagename=linux-image-$(BOARD)/' $(BUILDDIR)/kernel/scripts/package/mkdebian
	@sed -i 's/packagename=linux-image-$$version/packagename=linux-image-$(BOARD)-$$version/' $(BUILDDIR)/kernel/scripts/package/builddeb
	@cd $(BUILDDIR)/kernel && KCFLAGS=-Wno-attribute-alias ARCH=riscv CROSS_COMPILE="$(CROSS_COMPILE)" KDEB_SOURCENAME=linux-$(BOARD) $(MAKE) -j$(NPROCS) O=$(BUILDDIR)/kernel/ bindeb-pkg
	@if [ "$(ENABLE_GUIDANCE_FW)" = "1" ]; then \
		python3 $(VALIDATE_TOOL) --compiled-dtb \
			$(BUILDDIR)/kernel/arch/riscv/boot/dts/cvitek/$(BOARD_LINUX_DTB); \
	fi
	@cd $(BUILDDIR)/kernel && KCFLAGS=-Wno-attribute-alias ARCH=riscv CROSS_COMPILE="$(CROSS_COMPILE)" KDEB_SOURCENAME=linux-$(BOARD) $(MAKE) -j$(NPROCS) O=$(BUILDDIR)/kernel/ modules_install INSTALL_MOD_PATH=$(BUILDDIR)/kernel/modules headers_install INSTALL_HDR_PATH=$(BUILDDIR)/kernel/riscv/usr
	@cp $(BUILDDIR)/*.deb $(OUTPUT_DIR)/
	@touch $@

linux: $(BUILDDIR)/linux-compile-stamp

ifeq ($(CONFIRM),1)
linux-clean:
	@rm -rf $(BUILDDIR)/kernel
	@rm -f $(BUILDDIR)/linux-*-stamp
	@rm -f $(BUILDDIR)/linux-*.deb


else
linux-clean:
	@echo "linux-clean deletes the cached Kernel sources and stamps; the next build"
	@echo "re-clones and recompiles them.  Nothing was removed:"
	@echo "  make linux-clean CONFIRM=1"
	@exit 1
endif

$(BUILDDIR)/osdrv-prepare-checkout-stamp:
	@echo "$(COLOUR_GREEN)Checking out OSdrv for $(BOARD)$(END_COLOUR)"
	@mkdir -p $(BUILDDIR)
	@test "$(OFFLINE)" != 1 || test -d "$(call git-source,$(OSDRV_REPO))"
	@if [ "$(OFFLINE)" = 1 ] && [ -d "$(BUILDDIR)/osdrv/.git" ]; then echo "offline mode: reusing cached OSDRV"; else git clone -b $(OSDRV_BRANCH) $(GIT_CLONE_OPTS) $(call git-source,$(OSDRV_REPO)) $(BUILDDIR)/osdrv; fi
	@cd $(BUILDDIR)/osdrv && git checkout $(OSDRV_COMMIT)
	@touch $@

$(BUILDDIR)/osdrv-prepare-patch-stamp: $(BUILDDIR)/osdrv-prepare-checkout-stamp $(BUILDDIR)/linux-compile-stamp
	@echo "$(COLOUR_GREEN)Patching OSdrv for $(BOARD)$(END_COLOUR)"
	$(call copy_ko_action, $(BUILDDIR)/kernel/modules)
	@set -e; for file in $(OSDRV_PATCHES); do \
		echo "  $$(basename $$file)"; \
		git -C $(BUILDDIR)/osdrv apply --ignore-whitespace "$$file"; \
	done
	@if [ "$(ENABLE_GUIDANCE_FW)" = "1" ]; then \
		set -e; \
		for file in $(RTOS_FW_COMPONENT)/ports/osdrv/patches/*.patch; do \
			echo "  $$(basename $$file)"; \
			git -C $(BUILDDIR)/osdrv apply --ignore-whitespace "$$file"; \
		done; \
		grep -Fq '(cmdq->cmd_id >= SYS_CMD_INFO_LIMIT && cmdq->ip_id != IP_SYSTEM)' $(BUILDDIR)/osdrv/interdrv/rtos_cmdqu/rtos_cmdqu.c; \
		grep -Fq 'static DEFINE_MUTEX(send_wait_lock);' $(BUILDDIR)/osdrv/interdrv/rtos_cmdqu/rtos_cmdqu.c; \
		grep -Fq 'wait_list = kzalloc(sizeof(struct rtos_cmdqu_wait_list_t), GFP_KERNEL);' $(BUILDDIR)/osdrv/interdrv/rtos_cmdqu/rtos_cmdqu.c; \
		grep -Fq 'ret = rtos_cmdqu_send_wait(&cmdq, cmdq.cmd_id);' $(BUILDDIR)/osdrv/interdrv/rtos_cmdqu/rtos_cmdqu.c; \
		grep -Fq 'RTOS_CMDQU_EVENT_SLOT' $(BUILDDIR)/osdrv/interdrv/rtos_cmdqu/rtos_cmdqu.h; \
		grep -Fq 'rtos_cmdqu_wait_event' $(BUILDDIR)/osdrv/interdrv/rtos_cmdqu/rtos_cmdqu.c; \
		grep -Fq 'if (i == RTOS_CMDQU_EVENT_SLOT)' $(BUILDDIR)/osdrv/interdrv/rtos_cmdqu/rtos_cmdqu.c; \
	fi
	@touch $@

$(BUILDDIR)/osdrv-prepare-configure-stamp: $(BUILDDIR)/osdrv-prepare-patch-stamp
	@echo "$(COLOUR_GREEN)Configuring OSdrv for $(BOARD)$(END_COLOUR)"
	@touch $@

$(BUILDDIR)/osdrv-compile-stamp: $(BUILDDIR)/osdrv-prepare-configure-stamp
	@echo "$(COLOUR_GREEN)Building OSdrv for $(BOARD)$(END_COLOUR)"
	@cd $(BUILDDIR)/osdrv && $(OSDRV_ENV) $(MAKE) KERNEL_DIR=$(BUILDDIR)/kernel INSTALL_DIR=$(BUILDDIR)/osdrv/ko all
	@touch $@

$(BUILDDIR)/osdrv-package-stamp: $(BUILDDIR)/osdrv-compile-stamp
	@echo "$(COLOUR_GREEN)Packaging OSdrv for $(BOARD)$(END_COLOUR)"
	@$(eval KERNELRELEASE=$(shell basename $(BUILDDIR)/kernel/debian/linux-headers/usr/share/doc/linux-headers-* | cut -d '-' -f 3-))
	@mkdir -p $(BUILDDIR)/package/cvitek-osdrv-$(BOARD)-$(KERNELRELEASE)
	@cp -r /builder/deb/cvitek-osdrv/* $(BUILDDIR)/package/cvitek-osdrv-$(BOARD)-$(KERNELRELEASE)/
	@mkdir -pv $(BUILDDIR)/package/cvitek-osdrv-$(BOARD)-$(KERNELRELEASE)/mnt/system/ko/$(KERNELRELEASE)/
	@cp -p $(BUILDDIR)/osdrv/ko/*.ko $(BUILDDIR)/package/cvitek-osdrv-$(BOARD)-$(KERNELRELEASE)/mnt/system/ko/$(KERNELRELEASE)/
	@rm -f $(BUILDDIR)/package/cvitek-osdrv-$(BOARD)-$(KERNELRELEASE)/mnt/system/ko/$(KERNELRELEASE)/$(CHIP)_clock_cooling.ko
	@rm -f $(BUILDDIR)/package/cvitek-osdrv-$(BOARD)-$(KERNELRELEASE)/mnt/system/ko/$(KERNELRELEASE)/$(CHIP)_pwm.ko
	@rm -f $(BUILDDIR)/package/cvitek-osdrv-$(BOARD)-$(KERNELRELEASE)/mnt/system/ko/$(KERNELRELEASE)/$(CHIP)_rtc.ko
	@rm -f $(BUILDDIR)/package/cvitek-osdrv-$(BOARD)-$(KERNELRELEASE)/mnt/system/ko/$(KERNELRELEASE)/$(CHIP)_saradc.ko
	@rm -f $(BUILDDIR)/package/cvitek-osdrv-$(BOARD)-$(KERNELRELEASE)/mnt/system/ko/$(KERNELRELEASE)/$(CHIP)_wdt.ko
	@mkdir -pv $(BUILDDIR)/package/cvitek-osdrv-$(BOARD)-$(KERNELRELEASE)/mnt/system/ko/$(KERNELRELEASE)/3rd/
	@cp -p $(BUILDDIR)/osdrv/ko/3rd/*.ko $(BUILDDIR)/package/cvitek-osdrv-$(BOARD)-$(KERNELRELEASE)/mnt/system/ko/$(KERNELRELEASE)/3rd/
	@sed -i 's/Version: 1.0.0/Version: $(OSDRVVERSION)-$(KERNELRELEASE)/' $(BUILDDIR)/package/cvitek-osdrv-$(BOARD)-$(KERNELRELEASE)/DEBIAN/control
	@sed -i 's/Package: cvitek-osdrv/Package: cvitek-osdrv-$(BOARD)-$(KERNELRELEASE)/' $(BUILDDIR)/package/cvitek-osdrv-$(BOARD)-$(KERNELRELEASE)/DEBIAN/control
	@cd $(BUILDDIR)/package/ && dpkg-deb --build cvitek-osdrv-$(BOARD)-$(KERNELRELEASE) cvitek-osdrv-$(BOARD)-$(KERNELRELEASE)_$(OSDRVVERSION)-$(KERNELRELEASE)_$(DEB_ARCH).deb
	@cp $(BUILDDIR)/package/cvitek-osdrv-$(BOARD)-$(KERNELRELEASE)_$(OSDRVVERSION)-$(KERNELRELEASE)_$(DEB_ARCH).deb $(OUTPUT_DIR)/
	@touch $@

osdrv: $(BUILDDIR)/osdrv-package-stamp

ifeq ($(CONFIRM),1)
osdrv-clean:
	@rm -rf $(BUILDDIR)/osdrv
	@rm -f $(BUILDDIR)/osdrv-*-stamp


else
osdrv-clean:
	@echo "osdrv-clean deletes the cached OSDRV sources and stamps; the next build"
	@echo "re-clones and recompiles them.  Nothing was removed:"
	@echo "  make osdrv-clean CONFIRM=1"
	@exit 1
endif

$(BUILDDIR)/middleware-prepare-checkout-stamp:
	@echo "$(COLOUR_GREEN)Checking out Middleware for $(BOARD)$(END_COLOUR)"
	@mkdir -p $(BUILDDIR)
	@test "$(OFFLINE)" != 1 || test -d "$(call git-source,$(MIDDLEWARE_REPO))"
	@if [ "$(OFFLINE)" = 1 ] && [ -d "$(BUILDDIR)/middleware/.git" ]; then echo "offline mode: reusing cached middleware"; else git clone -b $(MIDDLEWARE_BRANCH) $(GIT_CLONE_OPTS) --recursive $(call git-source,$(MIDDLEWARE_REPO)) $(BUILDDIR)/middleware; fi
	@cd $(BUILDDIR)/middleware && git checkout $(MIDDLEWARE_COMMIT)
	@test "$(OFFLINE)" != 1 || test -d "$(call git-source,$(SENSOR_SUPPORT_REPO))"
	@git clone -b $(SENSOR_SUPPORT_BRANCH) $(GIT_CLONE_OPTS) --recursive $(call git-source,$(SENSOR_SUPPORT_REPO)) $(BUILDDIR)/middleware/component/isp
	@cd $(BUILDDIR)/middleware/component/isp && git checkout $(SENSOR_SUPPORT_COMMIT)
	@mkdir -p $(BUILDDIR)/middleware/sample/test_mmf
	@test "$(OFFLINE)" != 1 || test -d "$(call git-source,$(MEDIA_SERVER_REPO))"
	@git clone -b $(MEDIA_SERVER_BRANCH) $(GIT_CLONE_OPTS) --recursive $(call git-source,$(MEDIA_SERVER_REPO)) $(BUILDDIR)/middleware/sample/test_mmf/media_server-1.0.x
	@cd $(BUILDDIR)/middleware/sample/test_mmf/media_server-1.0.x && git checkout $(MEDIA_SERVER_COMMIT)
	@touch $@

$(BUILDDIR)/middleware-prepare-patch-stamp: $(BUILDDIR)/middleware-prepare-checkout-stamp $(BUILDDIR)/osdrv-compile-stamp
	@echo "$(COLOUR_GREEN)Patching Middleware for $(BOARD)$(END_COLOUR)"
	mkdir -pv $(BUILDDIR)/kernel/riscv/usr/include/linux/
	$(call copy_header_action, $(BUILDDIR)/kernel/riscv/usr/include)
	@$(foreach file,$(MIDDLEWARE_PATCHES),cd $(BUILDDIR)/middleware && git apply --ignore-whitespace $(file);)
	@$(foreach file,$(SENSOR_PATCHES),cd $(BUILDDIR)/middleware/component/isp && git apply --ignore-whitespace $(file);)
	sed -i 's|$$(ROOT_DIR)/../host-tools|/host-tools|g' $(BUILDDIR)/middleware/Makefile.param
	sed -i 's|^include $$(BUILD_PATH)/.config|-include $$(BUILD_PATH)/.config|g' $(BUILDDIR)/middleware/Makefile.param
	sed -i 's|^include $$(BUILD_PATH)/.config|-include $$(BUILD_PATH)/.config|g' $(BUILDDIR)/middleware/component/isp/Makefile
	sed -i 's|^include $$(BUILD_PATH)/.config|-include $$(BUILD_PATH)/.config|g' $(BUILDDIR)/middleware/component/isp/common/Makefile
	sed -i 's|^include $$(BUILD_PATH)/.config|-include $$(BUILD_PATH)/.config|g' $(BUILDDIR)/middleware/sample/common/Makefile
	[ -e $(BUILDDIR)/middleware/sample/mipi_tx ] || sed -i 's|cp -f sample/mipi_tx/sample_dsi|#cp -f sample/mipi_tx/sample_dsi|g' $(BUILDDIR)/middleware/Makefile
	[ -e $(BUILDDIR)/middleware/sample/cipher ] || sed -i 's|cp -f sample/cipher/sample_cipher|#cp -f sample/cipher/sample_cipher|g' $(BUILDDIR)/middleware/Makefile
	[ -e $(BUILDDIR)/middleware/sample/cvg ] || sed -i 's|cp -f sample/cvg/sample_cvg|#cp -f sample/cvg/sample_cvg|g' $(BUILDDIR)/middleware/Makefile
	sed -i 's|@cp -f modules/venc/vc_lib/bin/|#@cp -f modules/venc/vc_lib/bin/|g' $(BUILDDIR)/middleware/Makefile
	@touch $@

$(BUILDDIR)/middleware-prepare-configure-stamp: $(BUILDDIR)/middleware-prepare-patch-stamp
	@echo "$(COLOUR_GREEN)Configuring Middleware for $(BOARD)$(END_COLOUR)"
	@touch $@

$(BUILDDIR)/middleware-compile-stamp: $(BUILDDIR)/middleware-prepare-configure-stamp
	@echo "$(COLOUR_GREEN)Building Middleware for $(BOARD)$(END_COLOUR)"
	@cd $(BUILDDIR)/middleware && $(MIDDLEWARE_ENV) $(MAKE) KERNEL_DIR=$(BUILDDIR)/kernel all
	@mkdir -pv $(BUILDDIR)/middleware/install/system/
	@cd $(BUILDDIR)/middleware && $(MIDDLEWARE_ENV) $(MAKE) KERNEL_DIR=$(BUILDDIR)/kernel install DESTDIR=$(BUILDDIR)/middleware/install/system
	@touch $@

$(BUILDDIR)/middleware-package-stamp: $(BUILDDIR)/middleware-compile-stamp
	@echo "$(COLOUR_GREEN)Packaging Middleware for $(BOARD)$(END_COLOUR)"
	@mkdir -p $(BUILDDIR)/package/cvitek-middleware-$(BOARD)-$(MIDDLEWAREVERSION)
	@cp -r /builder/deb/cvitek-middleware/* $(BUILDDIR)/package/cvitek-middleware-$(BOARD)-$(MIDDLEWAREVERSION)/
	@mkdir -pv $(BUILDDIR)/package/cvitek-middleware-$(BOARD)-$(MIDDLEWAREVERSION)/mnt/system/
	@rsync -avpPxH $(BUILDDIR)/middleware/install/system/ $(BUILDDIR)/package/cvitek-middleware-$(BOARD)-$(MIDDLEWAREVERSION)/mnt/system/
	@mkdir -pv $(BUILDDIR)/package/cvitek-middleware-$(BOARD)-$(MIDDLEWAREVERSION)/usr/include/
	@mkdir -pv $(BUILDDIR)/package/cvitek-middleware-$(BOARD)-$(MIDDLEWAREVERSION)/usr/lib/
	@cp -p $(BUILDDIR)/middleware/sample/test_mmf/maix_mmf.h $(BUILDDIR)/package/cvitek-middleware-$(BOARD)-$(MIDDLEWAREVERSION)/usr/include/
	@cp -p $(BUILDDIR)/middleware/sample/test_mmf/maix_mmf/release.linux/libmaix_mmf.a $(BUILDDIR)/package/cvitek-middleware-$(BOARD)-$(MIDDLEWAREVERSION)/usr/lib/
	@sed -i 's/Version: 1.0.0/Version: $(MIDDLEWAREVERSION)/' $(BUILDDIR)/package/cvitek-middleware-$(BOARD)-$(MIDDLEWAREVERSION)/DEBIAN/control
	@sed -i 's/Package: cvitek-middleware/Package: cvitek-middleware-$(BOARD)/' $(BUILDDIR)/package/cvitek-middleware-$(BOARD)-$(MIDDLEWAREVERSION)/DEBIAN/control
	@cd $(BUILDDIR)/package/ && dpkg-deb --build cvitek-middleware-$(BOARD)-$(MIDDLEWAREVERSION) $(BUILDDIR)/package/cvitek-middleware-$(BOARD)_$(MIDDLEWAREVERSION)_$(DEB_ARCH).deb
	@cp $(BUILDDIR)/package/cvitek-middleware-$(BOARD)_$(MIDDLEWAREVERSION)_$(DEB_ARCH).deb $(OUTPUT_DIR)/
	@touch $@

middleware: $(BUILDDIR)/middleware-package-stamp

ifeq ($(CONFIRM),1)
middleware-clean:
	@rm -rf $(BUILDDIR)/middleware
	@rm -f $(BUILDDIR)/middleware-*-stamp


else
middleware-clean:
	@echo "middleware-clean deletes the cached middleware sources and stamps; the next build"
	@echo "re-clones and recompiles them.  Nothing was removed:"
	@echo "  make middleware-clean CONFIRM=1"
	@exit 1
endif

$(BUILDDIR)/vcodec-firmware-prepare-checkout-stamp:
	@echo "$(COLOUR_GREEN)Checking out vcodec-firmware for $(BOARD)$(END_COLOUR)"
	@mkdir -p $(BUILDDIR)/vcodec-firmware
	@cd $(BUILDDIR)/vcodec-firmware && wget -N https://github.com/sophgo/ramdisk/raw/$(VCODEC_RAMDISK_COMMIT)/rootfs/common_musl_riscv64/usr/share/fw_vcodec/coda980.bin
	@cd $(BUILDDIR)/vcodec-firmware && wget -N https://github.com/sophgo/ramdisk/raw/$(VCODEC_RAMDISK_COMMIT)/rootfs/common_musl_riscv64/usr/share/fw_vcodec/monet.bin
	@touch $@

$(BUILDDIR)/vcodec-firmware-package-stamp: $(BUILDDIR)/vcodec-firmware-prepare-checkout-stamp
	@echo "$(COLOUR_GREEN)Packaging vcodec-firmware for $(BOARD)$(END_COLOUR)"
	@mkdir -p $(BUILDDIR)/package/firmware-vcodec-$(CHIP)-$(MIDDLEWAREVERSION)
	@cp -r /builder/deb/firmware-vcodec-cv181x/* $(BUILDDIR)/package/firmware-vcodec-$(CHIP)-$(MIDDLEWAREVERSION)/
	@mkdir -pv $(BUILDDIR)/package/firmware-vcodec-$(CHIP)-$(MIDDLEWAREVERSION)/usr/share/fw_vcodec/
	@rsync -avpPxH $(BUILDDIR)/vcodec-firmware/ $(BUILDDIR)/package/firmware-vcodec-$(CHIP)-$(MIDDLEWAREVERSION)/usr/share/fw_vcodec/
	@sed -i 's/Version: 1.0.0/Version: $(MIDDLEWAREVERSION)/' $(BUILDDIR)/package/firmware-vcodec-$(CHIP)-$(MIDDLEWAREVERSION)/DEBIAN/control
	@sed -i 's/Package: firmware-vcodec-cv181x/Package: firmware-vcodec-$(CHIP)/' $(BUILDDIR)/package/firmware-vcodec-$(CHIP)-$(MIDDLEWAREVERSION)/DEBIAN/control
	@cd $(BUILDDIR)/package/ && dpkg-deb --build firmware-vcodec-$(CHIP)-$(MIDDLEWAREVERSION) firmware-vcodec-$(CHIP)_$(MIDDLEWAREVERSION)_$(DEB_ARCH).deb
	@cp $(BUILDDIR)/package/firmware-vcodec-$(CHIP)_$(MIDDLEWAREVERSION)_$(DEB_ARCH).deb $(OUTPUT_DIR)/
	@touch $@

vcodec-firmware: $(BUILDDIR)/vcodec-firmware-package-stamp

ifeq ($(CONFIRM),1)
vcodec-firmware-clean:
	@rm -rf $(BUILDDIR)/vcodec-firmware
	@rm -f $(BUILDDIR)/vcodec-firmware-*-stamp


else
vcodec-firmware-clean:
	@echo "vcodec-firmware-clean deletes the cached vcodec firmware sources and stamps; the next build"
	@echo "re-clones and recompiles them.  Nothing was removed:"
	@echo "  make vcodec-firmware-clean CONFIRM=1"
	@exit 1
endif

$(BUILDDIR)/uboot-prepare-checkout-stamp:
	@echo "$(COLOUR_GREEN)Checking out U-Boot for $(BOARD)$(END_COLOUR)"
	@mkdir -p $(BUILDDIR)
	@if [ "$(OFFLINE)" = 1 ] && [ -d "$(BUILDDIR)/u-boot/.git" ]; then echo "offline mode: reusing cached U-Boot"; else test "$(OFFLINE)" != 1 || test -d "$(call git-source,$(UBOOT_REPO))"; git clone $(GIT_CLONE_OPTS) $(call git-source,$(UBOOT_REPO)) $(BUILDDIR)/u-boot; fi
	@cd $(BUILDDIR)/u-boot && git checkout $(UBOOT_COMMIT)
	@touch $@

$(BUILDDIR)/uboot-prepare-patch-stamp: $(BUILDDIR)/uboot-prepare-checkout-stamp
	@echo "$(COLOUR_GREEN)Patching U-Boot for $(BOARD)$(END_COLOUR)"
	@if [ "$(OFFLINE)" = 1 ]; then echo "offline mode: reusing cached U-Boot patches"; else \
		$(foreach file,$(UBOOT_PATCHES),cd $(BUILDDIR)/u-boot && git apply --ignore-whitespace $(file);) \
		$(foreach file, $(wildcard $(CONFIG_ROOT)/common/dts/$(CHIP)/*), cp $(file) $(BUILDDIR)/u-boot/arch/riscv/dts/;) \
		$(foreach file, $(wildcard $(CONFIG_ROOT)/common/dts/$(CHIP)_$(ARCH)/*), cp $(file) $(BUILDDIR)/u-boot/arch/riscv/dts/;) \
		$(foreach file,$(BOARD_DTS_FILES),cp $(file) $(BUILDDIR)/u-boot/arch/riscv/dts/;) \
		cp $(BOARD_UBOOT_DEFCONFIG) $(BUILDDIR)/u-boot/configs/$(BOARD)_defconfig; \
		cp $(BOARD_UBOOT_HEADER) $(BUILDDIR)/u-boot/include/cvitek.h; \
		cp $(BOARD_UBOOT_INIT) $(BUILDDIR)/u-boot/board/cvitek/cvi_board_init.c; \
		python3 /builder/python/mmap_conv.py --type h $(BOARD_MEMMAP) $(BUILDDIR)/u-boot/include/cvi_board_memmap.h; \
		python3 /builder/python/mkcvipart.py $(BOARD_PARTITION_FILE) $(BUILDDIR)/u-boot/include/; \
		python3 /builder/python/mk_imgHeader.py $(BOARD_PARTITION_FILE) $(BUILDDIR)/u-boot/include/; \
	fi
	@touch $@

$(BUILDDIR)/uboot-prepare-configure-stamp: $(BUILDDIR)/uboot-prepare-patch-stamp
	@echo "$(COLOUR_GREEN)Configuring U-Boot for $(BOARD)$(END_COLOUR)"
	@if [ "$(OFFLINE)" = 1 ]; then echo "offline mode: reusing cached U-Boot configuration"; else cd $(BUILDDIR)/u-boot/ && $(MAKE) -j$(NPROCS) BOARD=cv181x CONFIG_USE_DEFAULT_ENV=y STORAGE_TYPE=$(STORAGE_TYPE) CHIP=$(UBOOT_CHIP) CVIBOARD=$(UBOOT_BOARD) CROSS_COMPILE="$(CROSS_COMPILE)" $(BOARD)_defconfig; fi
	@touch $@

$(BUILDDIR)/uboot-compile-stamp: $(BUILDDIR)/uboot-prepare-configure-stamp
	@echo "$(COLOUR_GREEN)Building U-Boot for $(BOARD)$(END_COLOUR)"
	@if [ "$(OFFLINE)" = 1 ] && [ -f "$(BUILDDIR)/u-boot.bin" ]; then echo "offline mode: reusing cached U-Boot binary"; else cd $(BUILDDIR)/u-boot/ && $(MAKE) -j$(NPROCS) BOARD=cv181x CONFIG_USE_DEFAULT_ENV=y STORAGE_TYPE=$(STORAGE_TYPE) CHIP=$(UBOOT_CHIP) CVIBOARD=$(UBOOT_BOARD) CROSS_COMPILE="$(CROSS_COMPILE)"; fi
	@if [ "$(OFFLINE)" = 1 ] && [ -f "$(BUILDDIR)/u-boot.bin" ]; then echo "offline mode: reusing cached U-Boot environment"; else cd $(BUILDDIR)/u-boot/ && $(MAKE) -j$(NPROCS) BOARD=cv181x CONFIG_USE_DEFAULT_ENV=y STORAGE_TYPE=$(STORAGE_TYPE) CHIP=$(UBOOT_CHIP) CVIBOARD=$(UBOOT_BOARD) CROSS_COMPILE="$(CROSS_COMPILE)" u-boot-initial-env; fi
	@if [ ! -f "$(BUILDDIR)/u-boot.bin" ] && [ -f "$(BUILDDIR)/u-boot/u-boot.bin" ]; then cp $(BUILDDIR)/u-boot/u-boot.bin $(BUILDDIR); fi
	@if [ ! -f "$(BUILDDIR)/u-boot.dtb" ] && [ -f "$(BUILDDIR)/u-boot/u-boot.dtb" ]; then cp $(BUILDDIR)/u-boot/u-boot.dtb $(BUILDDIR); fi
	@if [ ! -f "$(BUILDDIR)/u-boot-initial-env" ] && [ -f "$(BUILDDIR)/u-boot/u-boot-initial-env" ]; then cp $(BUILDDIR)/u-boot/u-boot-initial-env $(BUILDDIR); fi
	@touch $@

uboot: $(BUILDDIR)/uboot-compile-stamp

ifeq ($(CONFIRM),1)
uboot-clean:
	@rm -rf $(BUILDDIR)/u-boot
	@rm -f $(BUILDDIR)/uboot-*-stamp


else
uboot-clean:
	@echo "uboot-clean deletes the cached U-Boot sources and stamps; the next build"
	@echo "re-clones and recompiles them.  Nothing was removed:"
	@echo "  make uboot-clean CONFIRM=1"
	@exit 1
endif

$(BUILDDIR)/opensbi-prepare-checkout-stamp:
	@echo "$(COLOUR_GREEN)Checking out OpenSBI for $(BOARD)$(END_COLOUR)"
	@mkdir -p $(BUILDDIR)
	@test "$(OFFLINE)" != 1 || test -d "$(call git-source,$(OPENSBI_REPO))"
	@git clone -b $(OPENSBI_BRANCH) $(GIT_CLONE_OPTS) $(call git-source,$(OPENSBI_REPO)) $(BUILDDIR)/opensbi
	@cd $(BUILDDIR)/opensbi && git checkout $(OPENSBI_COMMIT)
#	git clone https://github.com/riscv-software-src/opensbi.git $(BUILDDIR)/opensbi
#	@cd $(BUILDDIR)/opensbi && git checkout a2b255b
	@touch $@


$(BUILDDIR)/opensbi-prepare-patch-stamp: $(BUILDDIR)/opensbi-prepare-checkout-stamp
	@echo "$(COLOUR_GREEN)Patching OpenSBI for $(BOARD)$(END_COLOUR)"
	@$(foreach file,$(OPENSBI_PATCHES),cd $(BUILDDIR)/opensbi && git apply --ignore-whitespace $(file);)
	@touch $@

$(BUILDDIR)/opensbi-compile-stamp: $(BUILDDIR)/opensbi-prepare-patch-stamp $(BUILDDIR)/uboot-compile-stamp
	@echo "$(COLOUR_GREEN)Building OpenSBI for $(BOARD)$(END_COLOUR)"
	@cd $(BUILDDIR)/opensbi && CROSS_COMPILE="$(CROSS_COMPILE)" make PLATFORM=generic FW_FDT_PATH=$(BUILDDIR)/u-boot.dtb
	@cp $(BUILDDIR)/opensbi/build/platform/generic/firmware/fw_dynamic.bin $(BUILDDIR) 
	@touch $@

opensbi: $(BUILDDIR)/opensbi-compile-stamp

ifeq ($(CONFIRM),1)
opensbi-clean:
	@rm -rf $(BUILDDIR)/opensbi
	@rm -f $(BUILDDIR)/opensbi-*-stamp


else
opensbi-clean:
	@echo "opensbi-clean deletes the cached OpenSBI sources and stamps; the next build"
	@echo "re-clones and recompiles them.  Nothing was removed:"
	@echo "  make opensbi-clean CONFIRM=1"
	@exit 1
endif

$(BUILDDIR)/fsbl-prepare-checkout-stamp:
	@echo "$(COLOUR_GREEN)Checking out FSBL for $(BOARD)$(END_COLOUR)"
	@mkdir -p $(BUILDDIR)
	@test "$(OFFLINE)" != 1 || test -d "$(call git-source,$(FSBL_REPO))"
	@git clone -b $(FSBL_BRANCH) $(GIT_CLONE_OPTS) $(call git-source,$(FSBL_REPO)) $(BUILDDIR)/fsbl
	@cd $(BUILDDIR)/fsbl && git checkout $(FSBL_COMMIT)
	@touch $@

$(BUILDDIR)/fsbl-prepare-patch-stamp: $(BUILDDIR)/fsbl-prepare-checkout-stamp
	@echo "$(COLOUR_GREEN)Patching FSBL for $(BOARD)$(END_COLOUR)"
	$(foreach file,$(FSBL_PATCHES),cd $(BUILDDIR)/fsbl && git apply --ignore-whitespace $(file);)
	@python3 /builder/python/mmap_conv.py --type h $(BOARD_MEMMAP) $(BUILDDIR)/fsbl/plat/$(FSBL_CHIP)/include/cvi_board_memmap.h
	@printf '\163\000\120\020\157\360\337\377' > $(BUILDDIR)/fsbl/blank.bin
	@: > $(BUILDDIR)/fsbl/no-blcp-2nd.bin
	@touch $@

$(BUILDDIR)/fsbl-compile-stamp: $(BUILDDIR)/fsbl-prepare-patch-stamp $(BUILDDIR)/opensbi-compile-stamp $(BUILDDIR)/uboot-compile-stamp $(FSBL_RTOS_TARGET)
	@echo "$(COLOUR_GREEN)Building FSBL for $(BOARD)$(END_COLOUR)"
	@if [ "$(OFFLINE)" = 1 ] && [ -s "$(BUILDDIR)/fip.bin" ]; then \
		echo "offline mode: reusing cached FSBL"; \
	else \
		test -f $(FSBL_BLCP_2ND_PATH); \
		cd $(BUILDDIR)/fsbl && OD_CLK_SEL=y $(MAKE) -j$(NPROCS) ARCH=$(ARCH) CHIP_ARCH=$(FSBL_CHIP) BOOT_CPU=$(BOOT_CPU) DDR_CFG=$(DDR_CFG) RTOS_ENABLE_FREERTOS=y BLCP_2ND_PATH=$(FSBL_BLCP_2ND_PATH) LOADER_2ND_PATH=$(BUILDDIR)/u-boot.bin CROSS_COMPILE=$(CROSS_COMPILE); \
		cp $(BUILDDIR)/fsbl/build/$(FSBL_CHIP)/fip.bin $(BUILDDIR); \
	fi
	@touch $@

$(BUILDDIR)/fsbl-package-stamp: $(BUILDDIR)/fsbl-compile-stamp
	@echo "$(COLOUR_GREEN)Packaging FSBL for $(BOARD)$(END_COLOUR)"
	@mkdir -p $(BUILDDIR)/package/cvitek-fsbl-$(BOARD)-$(FSBLVERSION)
	@cp -r /builder/deb/cvitek-fsbl/* $(BUILDDIR)/package/cvitek-fsbl-$(BOARD)-$(FSBLVERSION)/
	@chmod 755 $(BUILDDIR)/package/cvitek-fsbl-$(BOARD)-$(FSBLVERSION)/DEBIAN; chmod 644 $(BUILDDIR)/package/cvitek-fsbl-$(BOARD)-$(FSBLVERSION)/DEBIAN/control
	@find $(BUILDDIR)/package/cvitek-fsbl-$(BOARD)-$(FSBLVERSION) -type d -exec chmod 755 {} +
	@mkdir -p $(BUILDDIR)/package/cvitek-fsbl-$(BOARD)-$(FSBLVERSION)/boot/ $(BUILDDIR)/package/cvitek-fsbl-$(BOARD)-$(FSBLVERSION)/etc/
	@cp $(BUILDDIR)/fip.bin $(BUILDDIR)/package/cvitek-fsbl-$(BOARD)-$(FSBLVERSION)/boot/
	@cp $(BUILDDIR)/u-boot-initial-env $(BUILDDIR)/package/cvitek-fsbl-$(BOARD)-$(FSBLVERSION)/etc/
	@sed -i 's/Version: 1.0.0/Version: $(FSBLVERSION)/' $(BUILDDIR)/package/cvitek-fsbl-$(BOARD)-$(FSBLVERSION)/DEBIAN/control
	@sed -i 's/Package: cvitek-fsbl/Package: cvitek-fsbl-$(BOARD)/' $(BUILDDIR)/package/cvitek-fsbl-$(BOARD)-$(FSBLVERSION)/DEBIAN/control
	@rm -rf /tmp/cvitek-fsbl-$(BOARD)-$(FSBLVERSION); cp -a $(BUILDDIR)/package/cvitek-fsbl-$(BOARD)-$(FSBLVERSION) /tmp/; chmod 755 /tmp/cvitek-fsbl-$(BOARD)-$(FSBLVERSION)/DEBIAN; chmod 644 /tmp/cvitek-fsbl-$(BOARD)-$(FSBLVERSION)/DEBIAN/control; cd /tmp && dpkg-deb --build cvitek-fsbl-$(BOARD)-$(FSBLVERSION) $(BUILDDIR)/package/cvitek-fsbl-$(BOARD)-$(FSBLVERSION).deb
	@cp $(BUILDDIR)/package/cvitek-fsbl-$(BOARD)-$(FSBLVERSION).deb $(OUTPUT_DIR)/
	@touch $@

fsbl: $(BUILDDIR)/fsbl-package-stamp

ifeq ($(CONFIRM),1)
fsbl-clean:
	@rm -rf $(BUILDDIR)/fsbl
	@rm -rf $(BUILDDIR)/package/cvitek-fsbl-*
	@rm -f $(BUILDDIR)/fsbl-*-stamp


else
fsbl-clean:
	@echo "fsbl-clean deletes the cached FSBL sources and stamps; the next build"
	@echo "re-clones and recompiles them.  Nothing was removed:"
	@echo "  make fsbl-clean CONFIRM=1"
	@exit 1
endif

$(BUILDDIR)/cvi-pinmux-package-stamp:
	@echo "$(COLOUR_GREEN)Building pinned cvi_pinmux for $(BOARD)$(END_COLOUR)"
	@if [ "$(OFFLINE)" = 1 ]; then test -s "$(OFFLINE_CACHE)/downloads/pinmux.tar.gz"; fi
	@rm -rf $(PINMUX_SRC) $(PINMUX_PKG)
	@mkdir -p $(PINMUX_SRC) $(PINMUX_PKG)/DEBIAN $(PINMUX_PKG)/usr/bin
	@if [ "$(OFFLINE)" = 1 ]; then cp "$(OFFLINE_CACHE)/downloads/pinmux.tar.gz" "$(BUILDDIR)/cvi-pinmux-cv181x.tar.gz"; else curl --fail --location --retry 5 --retry-delay 3 --retry-all-errors --connect-timeout 20 https://github.com/Fishwaldo/sophgo-sg200x-packages/archive/$(PINMUX_COMMIT).tar.gz -o $(BUILDDIR)/cvi-pinmux-cv181x.tar.gz; fi
	@tar -xzf $(BUILDDIR)/cvi-pinmux-cv181x.tar.gz --strip-components=2 -C $(PINMUX_SRC) \
		sophgo-sg200x-packages-$(PINMUX_COMMIT)/cvi-pinmux-cv181x
	@$(PINMUX_CC) -static -Os -s -Wall -Wextra -o $(PINMUX_PKG)/usr/bin/cvi_pinmux \
		$(PINMUX_SRC)/cvi_pinmux.c $(PINMUX_SRC)/devmem.c
	@printf 'Package: cvi-pinmux-cv181x\nVersion: $(PINMUX_VERSION)\nArchitecture: riscv64\nMaintainer: MaixCAM image automation\nDescription: Pinmux control for CVITEK CV181x chips\n' > $(PINMUX_PKG)/DEBIAN/control
	@chmod 0755 $(PINMUX_PKG)/usr/bin/cvi_pinmux
	@dpkg-deb --build $(PINMUX_PKG) $(BUILDDIR)/package/cvi-pinmux-cv181x_$(PINMUX_VERSION)_$(DEB_ARCH).deb
	@cp $(BUILDDIR)/package/cvi-pinmux-cv181x_$(PINMUX_VERSION)_$(DEB_ARCH).deb $(OUTPUT_DIR)/
	@touch $@


# An offline build has no network, so the key must already be staged under the offline
# cache (next to pinmux.tar.gz) and the target only checks that it is there; an online
# build downloads it once, on demand.  Deleting the file re-downloads it, which is how a
# key rotated upstream reaches the image.
# 离线构建没有网络，key 必须预先放在 offline-cache 里（和 pinmux.tar.gz 放在一起），这个
# 目标就只检查它在不在；在线构建按需下载一次。删掉文件就会重新下载——上游轮换 key 时，
# 这就是让它进到镜像里的办法。
$(VENDOR_APT_KEY):
	@mkdir -p $(dir $@)
	@if [ "$(OFFLINE)" = 1 ]; then \
		test -s "$@" || { echo "offline vendor apt key missing: $@; stage it next to $(OFFLINE_CACHE)/downloads/pinmux.tar.gz" >&2; exit 1; }; \
	else \
		curl --fail --location --retry 5 --retry-delay 3 --retry-all-errors \
			--connect-timeout 20 https://sophgo.my-ho.st/public-key.asc -o "$@" \
			&& test -s "$@" || { echo "vendor apt key download failed: $@" >&2; exit 1; }; \
	fi

$(BUILDDIR)/image-prepare-stamp: $(VENDOR_APT_KEY_TARGET)
	@echo "$(COLOUR_GREEN)Preparing Image for $(BOARD)$(END_COLOUR)"
	@if [ "$(OFFLINE)" = 1 ] && [ ! -d "$(ROOTFS)" ] && [ ! -s "$(OFFLINE_CACHE)/rootfs/$(BOARD)-$(STORAGE_TYPE).tar" ]; then echo "offline rootfs cache missing: $(ROOTFS) or $(OFFLINE_CACHE)/rootfs/$(BOARD)-$(STORAGE_TYPE).tar" >&2; exit 1; fi
	@-mkdir $(BUILDDIR)
	@if [ "$(OFFLINE)" != 1 ] || [ ! -d "$(ROOTFS)" ]; then rm -rf $(ROOTFS); fi
	@-rm $(addon-targets)
	@mkdir -p $(ROOTFS)
	@if [ "$(OFFLINE)" = 1 ] && [ ! -e "$(ROOTFS)/etc" ]; then tar -xf "$(OFFLINE_CACHE)/rootfs/$(BOARD)-$(STORAGE_TYPE).tar" -C $(ROOTFS); fi

# debootstrap 是整条流水线里最慢的一步（780 个包，10–20 min），而且跟你刚改的东西毫无
# 关系：它只取决于 board/storage/mirror/vendor-apt/包列表。成功之后把结果按这五个输入
# 的哈希缓存成 tar，命中就只是解包（~40 s）。键必须包含包列表——否则改了包列表还从旧
# rootfs 出发，比慢更糟。`make image ROOTFS_CACHE=0` 强制真正重新 bootstrap。
# Bootstrap is the slowest step (780 packages, 10-20 min) and depends on exactly five
# inputs; after a success the result is cached under a hash of them, so a "rebuild" is a
# 40 s untar.  The key includes the package list on purpose: a cache that cannot tell the
# list changed would quietly build from a stale rootfs.  ROOTFS_CACHE=0 forces a real
# bootstrap.
	@if [ "$(OFFLINE)" = 1 ]; then :; else \
		bash /builder/ci/prepare-rootfs.sh \
			--board "$(BOARD)" --storage "$(STORAGE_TYPE)" \
			--rootfs "$(ROOTFS)" --cache-dir "$(ROOTFS_CACHE_DIR)" \
			--packages "$(_PACKAGES)" --mirror "$(DEBIAN_MIRROR)" \
			--vendor-apt "$(USE_VENDOR_APT)" \
			$(if $(filter 1,$(USE_VENDOR_APT)),--vendor-key "$(VENDOR_APT_KEY)") \
			--apt-http-proxy "$(APT_HTTP_PROXY)" \
			--apt-https-proxy "$(APT_HTTPS_PROXY)" \
			$(if $(filter 1,$(ROOTFS_CACHE)),,--no-cache); fi
	@touch $@

$(BUILDDIR)/image-addons-stamp: $(BUILDDIR)/image-prepare-stamp $(BUILDDIR)/fsbl-package-stamp $(BUILDDIR)/linux-compile-stamp $(MEDIA_IMAGE_TARGETS) $(LOCAL_PINMUX_TARGET) $(addon-targets)

ifeq ($(ENABLE_MEDIA_STACK),1)
	@[ -e $(ROOTFS)/usr/bin/devmem ] || ln -s busybox $(ROOTFS)/usr/bin/devmem

endif
	@echo "$(COLOUR_GREEN)Copying Deb files for installation on $(BOARD)$(END_COLOUR)"
	@cp $(BUILDDIR)/package/cvitek-fsbl-$(BOARD)-$(FSBLVERSION).deb $(ROOTFS)/tmp/install/

ifeq ($(ENABLE_MEDIA_STACK),1)
	@cp $(BUILDDIR)/package/cvitek-osdrv-*$(BOARD)*.deb $(ROOTFS)/tmp/install/
	@cp $(BUILDDIR)/package/cvitek-middleware-$(BOARD)_$(MIDDLEWAREVERSION)_$(DEB_ARCH).deb $(ROOTFS)/tmp/install/
	@cp $(BUILDDIR)/package/firmware-vcodec-$(CHIP)_$(MIDDLEWAREVERSION)_$(DEB_ARCH).deb $(ROOTFS)/tmp/install/

endif
	@cp $(BUILDDIR)/linux-image-$(BOARD)-*.deb $(ROOTFS)/tmp/install/
ifeq ($(ENABLE_DEV_TOOLS),1)
	@cp $(BUILDDIR)/linux-headers-*.deb $(ROOTFS)/tmp/install/
	@cp $(BUILDDIR)/linux-libc-dev*.deb $(ROOTFS)/tmp/install/
endif

ifeq ($(ENABLE_LOCAL_PINMUX),1)
	@cp $(BUILDDIR)/package/cvi-pinmux-cv181x_$(PINMUX_VERSION)_$(DEB_ARCH).deb $(ROOTFS)/tmp/install/

endif
	@touch $@


$(BUILDDIR)/image-customize-stamp: $(BUILDDIR)/image-addons-stamp $(BUILDDIR)/linux-compile-stamp $(BUILDDIR)/fsbl-package-stamp $(VENDOR_APT_KEY_TARGET)
	@echo "$(COLOUR_GREEN)Customizing Image for $(BOARD)$(END_COLOUR)"
	@mkdir -p $(ROOTFS)/tmp/install/
	@echo $(BOARD) > $(ROOTFS)/tmp/install/hostname
	@echo $(STORAGE_TYPE) > $(ROOTFS)/tmp/install/storage
	@echo $(BOARD) > $(ROOTFS)/tmp/install/board
	@sh -ec 'qemu_bin=/usr/bin/qemu-riscv64-static; \
		if [ ! -x "$${qemu_bin}" ]; then qemu_bin=/usr/bin/qemu-riscv64; fi; \
		cp -v "$${qemu_bin}" $(ROOTFS)/tmp/install/qemu-riscv64-static'
	@cp -v /builder/setup_rootfs.sh $(ROOTFS)/tmp/install/

ifeq ($(USE_VENDOR_APT),1)
	@cp -v $(VENDOR_APT_KEY) $(ROOTFS)/tmp/install/

endif
	@chroot $(ROOTFS) /tmp/install/qemu-riscv64-static /bin/sh /tmp/install/setup_rootfs.sh
	@rm -rf $(ROOTFS)/tmp/install/
	@umount $(ROOTFS)/proc || true
	@umount $(ROOTFS)/sys || true
	@umount $(ROOTFS)/run || true
	@umount $(ROOTFS)/dev || true
	@touch $@

$(BUILDDIR)/image-compile-stamp: $(BUILDDIR)/image-customize-stamp
	@echo "$(COLOUR_GREEN)Compiling Image for $(BOARD)$(END_COLOUR)"
	@rm -rf /tmp/genimage/
	@cd $(BUILDDIR) && genimage --config /builder/genimage_$(STORAGE_TYPE).cfg --tmppath /tmp/genimage --rootpath $(ROOTFS)
	@rm -rf /tmp/genimage/
	@# 根分区必须能被 5.10 挂载：e2fsprogs 1.47 默认打开 orphan_file（incompat 0x1000，
	@# 5.15 才有），带上它时内核会拒绝挂载根文件系统，表现为上电即卡死、无任何输出。
	@# 这里在打包处断言，而不是等板子黑屏才发现。
	@# The root filesystem must be mountable by 5.10: e2fsprogs 1.47 enables orphan_file
	@# (incompat 0x1000, Linux 5.15+) by default, and a root fs carrying it is refused at
	@# mount time -- the board just hangs with no output.  Assert it here, at packaging,
	@# instead of discovering it as a black screen.
	@if dumpe2fs -h $(BUILDDIR)/images/root.ext4 2>/dev/null | grep -q orphan_file; then \
		echo "ERROR: root.ext4 carries orphan_file, which the 5.10 kernel cannot mount" >&2; \
		exit 1; \
	fi
	@if [ "$(STORAGE_TYPE)" = "emmc" ]; then \
		python3 /builder/python/raw2cimg.py -v $(BUILDDIR)/images/sdcard.img $(BUILDDIR)/images $(BOARD_PARTITION_FILE); \
		mkdir -p /tmp/rom/; \
		cp $(BUILDDIR)/images/sdcard.img /tmp/rom/; \
		cp $(BOARD_PARTITION_FILE) /tmp/rom/partition_emmc.xml; \
		cp $(BUILDDIR)/fip.bin /tmp/rom/; \
		cd /tmp && zip $(BOARD)_$(STORAGE_TYPE).zip -r rom/; \
		cp /tmp/$(BOARD)_$(STORAGE_TYPE).zip $(OUTPUT_DIR)/; \
		echo "$(COLOUR_GREEN)Image for $(BOARD) is $(BOARD)_$(STORAGE_TYPE).zip$(END_COLOUR)"; \
	else \
		cp $(BUILDDIR)/images/sdcard.img $(OUTPUT_DIR)/$(BOARD)_$(STORAGE_TYPE).img; \
		echo "$(COLOUR_GREEN)Image for $(BOARD) is $(BOARD)_$(STORAGE_TYPE).img$(END_COLOUR)"; \
	fi 
	@touch $@

image: $(BUILDDIR)/image-compile-stamp

# Offline builds use the exact completed normal-build image. Recreating it
# with genimage changes filesystem metadata and can select stale boot inputs.
offline-image:
	@test -d "$(ROOTFS)/etc" || { echo "offline rootfs missing: $(ROOTFS)" >&2; exit 1; }
	@test -f "$(BUILDDIR)/image-customize-stamp" || { echo "offline rootfs was not customized by a normal image build" >&2; exit 1; }
	@test -f "$(BUILDDIR)/image-compile-stamp" || { echo "offline rootfs has no completed normal image build" >&2; exit 1; }
	@test -s "$(BUILDDIR)/images/sdcard.img" || { echo "offline normal image missing: $(BUILDDIR)/images/sdcard.img" >&2; exit 1; }
	@test ! -e "$(ROOTFS)/tmp/install" || { echo "offline rootfs still has pending package installation: $(ROOTFS)/tmp/install" >&2; exit 1; }
	@test -f "$(ROOTFS)/var/lib/dpkg/status" || { echo "offline rootfs has no dpkg status database" >&2; exit 1; }
	@grep -Fqx "Package: cvitek-fsbl-$(BOARD)" "$(ROOTFS)/var/lib/dpkg/status" || { echo "offline rootfs is missing the board FSBL package" >&2; exit 1; }
	@grep -Eq "^Package: linux-image-$(BOARD)-" "$(ROOTFS)/var/lib/dpkg/status" || { echo "offline rootfs is missing the board kernel package" >&2; exit 1; }
	@test -s "$(ROOTFS)/boot/fip.bin" || { echo "offline rootfs is missing /boot/fip.bin" >&2; exit 1; }
	@test -s "$(ROOTFS)/boot/uboot.env" || { echo "offline rootfs is missing /boot/uboot.env" >&2; exit 1; }
	@find "$(ROOTFS)/boot" -maxdepth 1 -type f -name 'vmlinuz-*' -size +0c -print -quit | grep -q . || { echo "offline rootfs is missing a kernel image" >&2; exit 1; }
	@find "$(ROOTFS)/boot/fdt" -type f -name '*.dtb' -size +0c -print -quit | grep -q . || { echo "offline rootfs is missing a device tree" >&2; exit 1; }
	@test -d "$(ROOTFS)/lib/modules" || { echo "offline rootfs is missing kernel modules" >&2; exit 1; }
	@grep -Eq '^[[:space:]]*label [^[:space:]]+' "$(ROOTFS)/boot/extlinux/extlinux.conf" || { echo "offline rootfs has no extlinux boot entry" >&2; exit 1; }
	@grep -Eq '^[[:space:]]*linux /vmlinuz-' "$(ROOTFS)/boot/extlinux/extlinux.conf" || { echo "offline rootfs extlinux entry has no kernel" >&2; exit 1; }
	@test -s "$(BUILDDIR)/u-boot.bin" || { echo "offline U-Boot binary missing: $(BUILDDIR)/u-boot.bin" >&2; exit 1; }
	@test -s "$(BUILDDIR)/fip.bin" || { echo "offline FSBL image missing: $(BUILDDIR)/fip.bin" >&2; exit 1; }

ifeq ($(ENABLE_MEDIA_STACK),1)
	@grep -Eq "^Package: cvitek-osdrv-$(BOARD)-" "$(ROOTFS)/var/lib/dpkg/status" || { echo "offline rootfs is missing the board OSDRV package" >&2; exit 1; }
	@grep -Fqx "Package: cvitek-middleware-$(BOARD)" "$(ROOTFS)/var/lib/dpkg/status" || { echo "offline rootfs is missing the board middleware package" >&2; exit 1; }
	@grep -Fqx "Package: firmware-vcodec-$(CHIP)" "$(ROOTFS)/var/lib/dpkg/status" || { echo "offline rootfs is missing the Vcodec firmware package" >&2; exit 1; }

endif

ifneq ($(strip $(MAIXCAM_SENSOR_CONFIG)),)
	@grep -Fqx "Package: sensor-config-$(BOARD)" "$(ROOTFS)/var/lib/dpkg/status" || { echo "offline rootfs is missing the board sensor-config package" >&2; exit 1; }
	@test -s "$(ROOTFS)/mnt/data/$(MAIXCAM_SENSOR_CONFIG)" || { echo "offline rootfs is missing sensor profile $(MAIXCAM_SENSOR_CONFIG)" >&2; exit 1; }
	@test -x "$(ROOTFS)/etc/init.d/sensor-config.sh" || { echo "offline rootfs is missing sensor-config startup script" >&2; exit 1; }
	@test -f "$(ROOTFS)/etc/systemd/system/sensor-config.service" || { echo "offline rootfs is missing sensor-config service" >&2; exit 1; }
	@grep -Fqx "SENSOR_CONFIG_DEFAULT=/mnt/data/$(MAIXCAM_SENSOR_CONFIG)" "$(ROOTFS)/etc/default/maixcam-sensor-config" || { echo "offline rootfs has the wrong fixed sensor profile" >&2; exit 1; }
	@grep -Fqx "SENSOR_CONFIG_FIXED=$(MAIXCAM_SENSOR_FIXED)" "$(ROOTFS)/etc/default/maixcam-sensor-config" || { echo "offline rootfs has the wrong fixed sensor setting" >&2; exit 1; }

endif

ifneq ($(strip $(MAIXCAM_SENSOR_PQ)),)
	@test -s "$(ROOTFS)/mnt/cfg/param/cvi_sdr_bin" || { echo "offline rootfs is missing sensor PQ data $(MAIXCAM_SENSOR_PQ)" >&2; exit 1; }


endif
	@if [ "$(STORAGE_TYPE)" = "emmc" ]; then \
		python3 /builder/python/raw2cimg.py -v "$(BUILDDIR)/images/sdcard.img" "$(BUILDDIR)/images" "$(BOARD_PARTITION_FILE)"; \
		mkdir -p /tmp/rom/; \
		cp "$(BUILDDIR)/images/sdcard.img" /tmp/rom/; \
		cp "$(BOARD_PARTITION_FILE)" /tmp/rom/partition_emmc.xml; \
		cp "$(BUILDDIR)/fip.bin" /tmp/rom/; \
		cd /tmp && zip "$(BOARD)_$(STORAGE_TYPE).zip" -r rom/; \
		cp "/tmp/$(BOARD)_$(STORAGE_TYPE).zip" "$(OUTPUT_DIR)/"; \
	else \
		cp "$(BUILDDIR)/images/sdcard.img" "$(OUTPUT_DIR)/$(BOARD)_$(STORAGE_TYPE).img"; \
		cmp -s "$(BUILDDIR)/images/sdcard.img" "$(OUTPUT_DIR)/$(BOARD)_$(STORAGE_TYPE).img"; \
	fi
	@test -s "$(OUTPUT_DIR)/$(BOARD)_$(STORAGE_TYPE).img" || test -s "$(OUTPUT_DIR)/$(BOARD)_$(STORAGE_TYPE).zip"

image-clean:
	@rm -rf $(ROOTFS)
	@rm -f $(BUILDDIR)/image-*-stamp $(addon-targets)
	@rm -f $(OUTPUT_DIR)/$(BOARD)_$(STORAGE_TYPE).img $(OUTPUT_DIR)/$(BOARD)_$(STORAGE_TYPE).zip

image-clean-customize:
	@rm -f $(BUILDDIR)/image-customize-stamp

# `make clean` 删的是内核/U-Boot/OpenSBI/FSBL/osdrv/middleware 的检出与 stamp：下一次
# 构建要重新 clone 并重编全部（几十分钟），连带把 sdk 缓存也废掉。这是个有意的动作，
# 不应该被一次手滑的调用触发——所以没有 CONFIRM=1 就只打印后果并失败。
# `make clean` deletes those checkouts and stamps; the next build re-clones and recompiles
# everything.  That is a deliberate act: without CONFIRM=1 this prints what it would cost
# and fails, which is also how "why is it rebuilding the world?" gets answered.
ifeq ($(CONFIRM),1)
clean: opensbi-clean uboot-clean linux-clean osdrv-clean middleware-clean fsbl-clean
else
clean:
	@echo "make clean removes the kernel, u-boot, opensbi, fsbl, osdrv and middleware" >&2
	@echo "checkouts and every compiled artifact: the next build re-clones and recompiles" >&2
	@echo "all of them (tens of minutes)." >&2
	@echo "Nothing was removed.  Re-run as: make clean CONFIRM=1" >&2
	@exit 1
endif

# 一眼看出"这次为什么全量重建"：哪些 stamp 在、哪些不在。
# Why a build is rebuilding everything, without reading a log.
cache-status:
	@echo "build cache: $(BUILDDIR)"
	@printf '  stamps: %s\n' "$$(ls -1 $(BUILDDIR) 2>/dev/null | grep -c 'stamp$$')"
	@for s in linux-compile-stamp uboot-compile-stamp opensbi-compile-stamp \
		fsbl-compile-stamp osdrv-compile-stamp middleware-compile-stamp \
		image-prepare-stamp image-compile-stamp rtos-fw-stamp; do \
		if [ -e "$(BUILDDIR)/$$s" ]; then echo "  present  $$s"; \
		else echo "  MISSING  $$s"; fi; done

.PHONY: image clean opensbi uboot linux osdrv middleware fsbl fsbl-clean uboot-clean linux-clean opensbi-clean cache-status
