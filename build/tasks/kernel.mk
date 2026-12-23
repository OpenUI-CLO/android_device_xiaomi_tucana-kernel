# OpenUI (DV16, 22-11-2026): compila el kernel de tucana dentro de m con la cadena LLVM completa
# (LLVM=1 LLVM_IAS=1). El build de Android 16 prohibe gcc, clang, as, ld y ar en el PATH: todas las
# herramientas van por ruta absoluta. LD tambien en la linea de make: con el Makefile de 16400, sin "lld"
# en LD el enlace no recibia -O2; con el de lineage-20 hace falta igual, para la ruta absoluta.
# Sin CLANG_TRIPLE: el Makefile de lineage-20 no lo usa (saca el --target de CROSS_COMPILE).
ifeq ($(TARGET_DEVICE),tucana)
ifneq ($(TARGET_KERNEL_SOURCE),)

KERNEL_CLANG := $(abspath prebuilts/clang/host/linux-x86/clang-r522817/bin)
KERNEL_CC := $(KERNEL_CLANG)/clang
ifeq ($(USE_CCACHE),1)
ifneq ($(CCACHE_EXEC),)
KERNEL_CC := $(CCACHE_EXEC) $(KERNEL_CLANG)/clang
endif
endif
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
	CROSS_COMPILE=aarch64-linux-gnu- LLVM=1 LLVM_IAS=1 \
	CC="$(KERNEL_CC)" LD=$(KERNEL_CLANG)/ld.lld AR=$(KERNEL_CLANG)/llvm-ar \
	NM=$(KERNEL_CLANG)/llvm-nm OBJCOPY=$(KERNEL_CLANG)/llvm-objcopy \
	OBJDUMP=$(KERNEL_CLANG)/llvm-objdump STRIP=$(KERNEL_CLANG)/llvm-strip \
	READELF=$(KERNEL_CLANG)/llvm-readelf \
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
# '*.conf': los techpack eligen lo que compilan con ficheros asi (techpack/audio/config/sm6150auto.conf).
KERNEL_SRC_FILES := $(shell find $(TARGET_KERNEL_SOURCE) -name .git -prune -o -type f \( -name '*.[chS]' -o -name 'Kconfig*' -o -name 'Makefile*' -o -name 'Kbuild*' -o -name '*.dts' -o -name '*.dtsi' -o -name '*.config' -o -name '*_defconfig' -o -name '*.conf' \) -print)
# Cabeceras UAPI del kernel para userspace: headers_install las deja en $(KERNEL_OUT)/usr/include, que los
# Android.mk de LA.UM (media, display, audio...) ponen con -I y de la que dependen como
# $(TARGET_OUT_INTERMEDIATES)/KERNEL_OBJ/usr. Sin ellas se compila contra las de bionic, que no llevan
# las extensiones de Qualcomm (V4L2_MPEG_VIDC_*, msm_*). El kernel depende del sello para que nunca haya
# dos make a la vez sobre el mismo O=.
# asm/ y asm-generic/ se quitan: son las de arm64, y este directorio va con -I por delante de las de bionic
# tambien al compilar para 32 bits (asm/unistd.h daria los numeros de llamada de arm64) y sus tipos chocan
# con los de bionic (struct sigaction). Las cabeceras de arquitectura las pone bionic, por arquitectura.
KERNEL_HEADERS_STAMP := $(KERNEL_OUT)/.headers_install.stamp
# OpenUI (h4-3b): the UAPI headers of techpack/audio (msm_audio_calibration.h, devdep_params.h,
# voice_params.h...). headers_install runs "$(hdr-inst)=techpack" with no dst, so they land in
# usr/audio/include/uapi/{linux,sound}, already stripped of __user; the audio HAL of CLO
# (primary-hal/hal/Android.mk) looks for them with -I .../KERNEL_OBJ/usr/techpack/audio/include. A
# relative symlink gives it that path: no copy to go stale and no change in the HAL or the kernel.
KERNEL_UAPI_FILES := $(filter $(TARGET_KERNEL_SOURCE)/include/uapi/% $(TARGET_KERNEL_SOURCE)/arch/arm64/include/uapi/% $(TARGET_KERNEL_SOURCE)/techpack/audio/include/uapi/%,$(KERNEL_SRC_FILES))
$(KERNEL_HEADERS_STAMP): $(KERNEL_CONFIG_FILE) $(KERNEL_UAPI_FILES)
	$(KERNEL_ENV) $(KERNEL_MAKE) -j$(KERNEL_JOBS) $(KERNEL_MAKE_FLAGS) headers_install
	rm -rf $(KERNEL_OUT)/usr/include/asm
	rm -f $(addprefix $(KERNEL_OUT)/usr/include/asm-generic/,signal.h signal-defs.h siginfo.h)
	# linux/swab.h de 4.14 llama a __arch_swab32(), que en arm de 32 bits define asm/swab.h como funcion
	# inline; el asm/swab.h de bionic (el que queda al quitar asm/) solo deja el #define, y cualquier
	# modulo de 32 bits que incluya <netinet/in.h> con estas cabeceras delante no compila. Sin el de
	# 4.14 se usa el linux/swab.h de bionic, que va con __builtin_bswap y casa con su asm/.
	rm -f $(KERNEL_OUT)/usr/include/linux/swab.h
	test -f $(KERNEL_OUT)/usr/audio/include/uapi/sound/devdep_params.h
	mkdir -p $(KERNEL_OUT)/usr/techpack/audio
	ln -sfn ../../audio/include/uapi $(KERNEL_OUT)/usr/techpack/audio/include
	touch $@

$(KERNEL_OUT)/usr: $(KERNEL_HEADERS_STAMP)

$(KERNEL_IMAGE): $(KERNEL_CONFIG_FILE) $(KERNEL_TOOL_DEPS) $(KERNEL_SRC_FILES) $(KERNEL_HEADERS_STAMP)
	$(KERNEL_ENV) $(KERNEL_MAKE) -j$(KERNEL_JOBS) $(KERNEL_MAKE_FLAGS) Image.gz dtbs modules
	rm -rf $(KERNEL_OUT)/modules_stage $(KERNEL_MODULES_OUT)
	mkdir -p $(KERNEL_OUT)/modules_stage $(KERNEL_MODULES_OUT)
	$(KERNEL_ENV) $(KERNEL_MAKE) -j$(KERNEL_JOBS) $(KERNEL_MAKE_FLAGS) INSTALL_MOD_PATH=$(KERNEL_OUT_ABS)/modules_stage INSTALL_MOD_STRIP=1 modules_install
	# Si el cambio solo toca modulos, kbuild no reescribe Image.gz y quedaria mas vieja que sus fuentes:
	# ninja repetiria esta receta en cada m ("Missing restat?"). El contenido no cambia.
	# Va ANTES de copiar los .ko: su regla (mas abajo) no les cambia la fecha, asi que tienen que quedar
	# mas nuevos que Image.gz o ninja los daria por viejos en cada m y reharia vendor.img siempre.
	# Si la comprobacion de firma falla despues, ninja no apunta la receta como hecha y la repite.
	touch $@
	# Sin '\;': kati y ninja se comen la barra. Con '+' no hace falta escapar nada.
	find $(KERNEL_OUT)/modules_stage -name '*.ko' -exec cp -t $(KERNEL_MODULES_OUT) {} +
	# Con MODULE_SIG_FORCE=y un .ko sin firma daria -ENOKEY en el telefono: que falle aqui, con su nombre.
	# Va en esta receta y no en la de los .ko: 'm kernel' no depende de ellos, y esa regla no tiene
	# objetivos mientras TARGET_KERNEL_MODULES este vacio.
	for m in $(KERNEL_MODULES_OUT)/*.ko; do test -f "$$m" || continue; tail -c 28 "$$m" | grep -a -q 'Module signature appended' || { echo "kernel.mk: modulo sin firma: $$m" >&2; exit 1; }; done

# Los .ko los firma modules_install (strip y despues firma); el build no les hace strip (kernel-board.mk).
$(addprefix $(KERNEL_MODULES_OUT)/,$(TARGET_KERNEL_MODULES)): $(KERNEL_IMAGE)
	@test -f $@

$(INSTALLED_KERNEL_TARGET): $(KERNEL_IMAGE)
	$(copy-file-to-target)

# El dtb de CLO lleva en /firmware/android/fstab el fstab de primera etapa
# de la MIUI (solo vendor). El init de Android 16 lo usaria en vez del fstab del ramdisk y /system no
# montaria; en recovery, duplicaria /vendor. init descarta el nodo si su status no es "ok"
# (IsDtFstabCompatible): se le pone status = "disabled" con una overlay al copiar cada dtb a dtb.img, y
# el build falla si fdtget no lo lee. El arbol del kernel no cambia: la MIUI (T1) necesita ese fstab. La
# dtbo de stock no nombra /firmware, asi que el ABL no lo deshace al aplicarla.
KERNEL_K2_DTS := device/xiaomi/tucana-kernel/dts/fstab-disabled.dts
KERNEL_K2_OUT := $(PRODUCT_OUT)/obj/KERNEL_DTB
KERNEL_K2_TOOLS := $(addprefix $(HOST_OUT_EXECUTABLES)/,dtc fdtoverlay fdtget)

ifdef INSTALLED_DTBIMAGE_TARGET
ifndef BOARD_PREBUILT_DTBIMAGE_DIR
$(INSTALLED_DTBIMAGE_TARGET): $(KERNEL_IMAGE) $(KERNEL_K2_DTS) $(KERNEL_K2_TOOLS)
	rm -rf $(KERNEL_K2_OUT)
	mkdir -p $(KERNEL_K2_OUT)
	$(HOST_OUT_EXECUTABLES)/dtc -I dts -O dtb -o $(KERNEL_K2_OUT)/fstab-disabled.dtbo $(KERNEL_K2_DTS)
	$(foreach d,$(TARGET_KERNEL_DTB),$(HOST_OUT_EXECUTABLES)/fdtoverlay -i $(KERNEL_OUT)/arch/arm64/boot/dts/$(d) -o $(KERNEL_K2_OUT)/$(notdir $(d)) $(KERNEL_K2_OUT)/fstab-disabled.dtbo && test "$$($(HOST_OUT_EXECUTABLES)/fdtget -t s $(KERNEL_K2_OUT)/$(notdir $(d)) /firmware/android/fstab status)" = disabled &&) true
	cat $(addprefix $(KERNEL_K2_OUT)/,$(notdir $(TARGET_KERNEL_DTB))) > $@
endif
endif

KERNEL_DTBO_OUT := $(PRODUCT_OUT)/obj/KERNEL_DTBO
KERNEL_MKDTIMG := prebuilts/misc/linux-x86/libufdt/mkdtimg

ifneq ($(TARGET_KERNEL_DTBO),)
ifdef BOARD_PREBUILT_DTBOIMAGE
$(BOARD_PREBUILT_DTBOIMAGE): $(KERNEL_IMAGE) $(INSTALLED_DTBIMAGE_TARGET) $(KERNEL_MKDTIMG) $(HOST_OUT_EXECUTABLES)/ufdt_apply_overlay
	rm -rf $(KERNEL_DTBO_OUT)
	mkdir -p $(KERNEL_DTBO_OUT)
	$(foreach d,$(TARGET_KERNEL_DTBO),$(HOST_OUT_EXECUTABLES)/ufdt_apply_overlay $(KERNEL_K2_OUT)/$(notdir $(firstword $(TARGET_KERNEL_DTB))) $(KERNEL_OUT)/arch/arm64/boot/dts/$(d) $(KERNEL_DTBO_OUT)/test-$(notdir $(d)) &&) true
	$(KERNEL_MKDTIMG) create $@ --page_size=$(BOARD_KERNEL_PAGESIZE) $(addprefix $(KERNEL_OUT)/arch/arm64/boot/dts/,$(TARGET_KERNEL_DTBO))
endif
endif

.PHONY: kernel
kernel: $(INSTALLED_KERNEL_TARGET)

.PHONY: kernel-headers
kernel-headers: $(KERNEL_HEADERS_STAMP)

endif
endif
