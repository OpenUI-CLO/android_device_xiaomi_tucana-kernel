# OpenUI (DV16, 22-11-2026): compila el kernel de tucana dentro de m con la cadena LLVM completa
# (LLVM=1 LLVM_IAS=1). El build de Android 16 prohibe gcc, clang, as, ld y ar en el PATH: todas las
# herramientas van por ruta absoluta. LD tambien en la linea de make: Kbuild.include calcula ld-name
# antes de que el Makefile ponga LD, y sin "lld" el enlace no recibe -O2.
ifeq ($(TARGET_DEVICE),tucana)
ifneq ($(TARGET_KERNEL_SOURCE),)

KERNEL_CLANG := $(abspath prebuilts/clang/host/linux-x86/clang-r522817/bin)
KERNEL_MAKE := $(abspath prebuilts/build-tools/linux-x86/bin/make)
# ninja no reparte trabajos al make del kernel: sin -j compila de uno en uno. 8 por defecto (WSL con 12
# procesadores y 22 GB); se puede cambiar con KERNEL_JOBS en el BoardConfig.
KERNEL_JOBS ?= 8
KERNEL_SRC := $(abspath $(TARGET_KERNEL_SOURCE))
KERNEL_OUT_ABS := $(abspath $(KERNEL_OUT))
KERNEL_BASE_CONFIG := $(firstword $(TARGET_KERNEL_CONFIG))
KERNEL_FRAGMENTS := $(addprefix $(KERNEL_SRC)/arch/arm64/configs/,$(wordlist 2,99,$(TARGET_KERNEL_CONFIG)))
KERNEL_TOOL_DEPS := $(HOST_OUT_EXECUTABLES)/dtc $(HOST_OUT_EXECUTABLES)/ufdt_apply_overlay
KERNEL_ENV := PATH=$(KERNEL_CLANG):$(abspath prebuilts/build-tools/linux-x86/bin):$$PATH
KERNEL_MAKE_FLAGS := -C $(KERNEL_SRC) O=$(KERNEL_OUT_ABS) ARCH=arm64 \
	CROSS_COMPILE=aarch64-linux-gnu- CLANG_TRIPLE=aarch64-linux-gnu- LLVM=1 LLVM_IAS=1 \
	CC=$(KERNEL_CLANG)/clang LD=$(KERNEL_CLANG)/ld.lld AR=$(KERNEL_CLANG)/llvm-ar \
	NM=$(KERNEL_CLANG)/llvm-nm OBJCOPY=$(KERNEL_CLANG)/llvm-objcopy \
	OBJDUMP=$(KERNEL_CLANG)/llvm-objdump STRIP=$(KERNEL_CLANG)/llvm-strip \
	HOSTCC=$(KERNEL_CLANG)/clang HOSTCXX=$(KERNEL_CLANG)/clang++ HOSTLDFLAGS=-fuse-ld=lld \
	DTC_EXT=$(abspath $(HOST_OUT_EXECUTABLES)/dtc) \
	DTC_OVERLAY_TEST_EXT=$(abspath $(HOST_OUT_EXECUTABLES)/ufdt_apply_overlay) \
	DEPMOD=true KBUILD_BUILD_USER=openui KBUILD_BUILD_HOST=openui

KERNEL_CONFIG_FILE := $(KERNEL_OUT)/.config
KERNEL_IMAGE := $(KERNEL_OUT)/arch/arm64/boot/Image.gz

$(KERNEL_CONFIG_FILE): $(addprefix $(TARGET_KERNEL_SOURCE)/arch/arm64/configs/,$(TARGET_KERNEL_CONFIG))
	@mkdir -p $(KERNEL_OUT)
	$(KERNEL_ENV) $(KERNEL_MAKE) $(KERNEL_MAKE_FLAGS) $(KERNEL_BASE_CONFIG)
	$(if $(KERNEL_FRAGMENTS),$(KERNEL_ENV) ARCH=arm64 $(KERNEL_SRC)/scripts/kconfig/merge_config.sh -m -O $(KERNEL_OUT_ABS) $(KERNEL_OUT_ABS)/.config $(KERNEL_FRAGMENTS))
	$(KERNEL_ENV) $(KERNEL_MAKE) $(KERNEL_MAKE_FLAGS) olddefconfig

# A16 no deja que un fichero real dependa de un PHONY: se depende de los fuentes del kernel. kati vuelve a
# evaluar este find cuando cambian los directorios, asi un cambio en el arbol del kernel entra en m.
KERNEL_SRC_FILES := $(shell find $(TARGET_KERNEL_SOURCE) -name .git -prune -o -type f \( -name '*.[chS]' -o -name 'Kconfig*' -o -name 'Makefile*' -o -name 'Kbuild*' -o -name '*.dts' -o -name '*.dtsi' -o -name '*.config' -o -name '*_defconfig' \) -print)
# Cabeceras UAPI del kernel para userspace: headers_install las deja en $(KERNEL_OUT)/usr/include, que los
# Android.mk de LA.UM (media, display, audio...) ponen con -I y de la que dependen como
# $(TARGET_OUT_INTERMEDIATES)/KERNEL_OBJ/usr. Sin ellas se compila contra las de bionic, que no llevan
# las extensiones de Qualcomm (V4L2_MPEG_VIDC_*, msm_*). El kernel depende del sello para que nunca haya
# dos make a la vez sobre el mismo O=.
# asm/ y asm-generic/ se quitan: son las de arm64, y este directorio va con -I por delante de las de bionic
# tambien al compilar para 32 bits (asm/unistd.h daria los numeros de llamada de arm64) y sus tipos chocan
# con los de bionic (struct sigaction). Las cabeceras de arquitectura las pone bionic, por arquitectura.
KERNEL_HEADERS_STAMP := $(KERNEL_OUT)/.headers_install.stamp
KERNEL_UAPI_FILES := $(filter $(TARGET_KERNEL_SOURCE)/include/uapi/% $(TARGET_KERNEL_SOURCE)/arch/arm64/include/uapi/%,$(KERNEL_SRC_FILES))
$(KERNEL_HEADERS_STAMP): $(KERNEL_CONFIG_FILE) $(KERNEL_UAPI_FILES)
	$(KERNEL_ENV) $(KERNEL_MAKE) -j$(KERNEL_JOBS) $(KERNEL_MAKE_FLAGS) headers_install
	rm -rf $(KERNEL_OUT)/usr/include/asm
	rm -f $(addprefix $(KERNEL_OUT)/usr/include/asm-generic/,signal.h signal-defs.h siginfo.h)
	touch $@

$(KERNEL_OUT)/usr: $(KERNEL_HEADERS_STAMP)

$(KERNEL_IMAGE): $(KERNEL_CONFIG_FILE) $(KERNEL_TOOL_DEPS) $(KERNEL_SRC_FILES) $(KERNEL_HEADERS_STAMP)
	$(KERNEL_ENV) $(KERNEL_MAKE) -j$(KERNEL_JOBS) $(KERNEL_MAKE_FLAGS) Image.gz dtbs modules
	rm -rf $(KERNEL_OUT)/modules_stage $(KERNEL_MODULES_OUT)
	mkdir -p $(KERNEL_OUT)/modules_stage $(KERNEL_MODULES_OUT)
	$(KERNEL_ENV) $(KERNEL_MAKE) -j$(KERNEL_JOBS) $(KERNEL_MAKE_FLAGS) INSTALL_MOD_PATH=$(KERNEL_OUT_ABS)/modules_stage INSTALL_MOD_STRIP=1 modules_install
	# Sin '\;': kati y ninja se comen la barra. Con '+' no hace falta escapar nada.
	find $(KERNEL_OUT)/modules_stage -name '*.ko' -exec cp -t $(KERNEL_MODULES_OUT) {} +

# Los .ko los firma modules_install (strip y despues firma); el build no les hace strip (kernel-board.mk).
$(addprefix $(KERNEL_MODULES_OUT)/,$(TARGET_KERNEL_MODULES)): $(KERNEL_IMAGE)
	@test -f $@

$(INSTALLED_KERNEL_TARGET): $(KERNEL_IMAGE)
	$(copy-file-to-target)

ifdef INSTALLED_DTBIMAGE_TARGET
ifndef BOARD_PREBUILT_DTBIMAGE_DIR
$(INSTALLED_DTBIMAGE_TARGET): $(KERNEL_IMAGE)
	cat $(addprefix $(KERNEL_OUT)/arch/arm64/boot/dts/,$(TARGET_KERNEL_DTB)) > $@
endif
endif

.PHONY: kernel
kernel: $(INSTALLED_KERNEL_TARGET)

.PHONY: kernel-headers
kernel-headers: $(KERNEL_HEADERS_STAMP)

endif
endif
