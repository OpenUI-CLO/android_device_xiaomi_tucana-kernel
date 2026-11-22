# OpenUI (DV16, 22-11-2026): kernel compilado dentro de m. Lo incluye el BoardConfig.mk de tucana,
# despues de fijar TARGET_KERNEL_MODULES. Fija lo que el build lee antes de build/tasks.
#   TARGET_KERNEL_SOURCE   arbol del kernel (kernel/xiaomi/tucana)
#   TARGET_KERNEL_CONFIG   defconfig base y fragmentos, relativos a arch/arm64/configs
#   TARGET_KERNEL_DTB      dtb que va en boot.img, relativo a arch/arm64/boot/dts
#   TARGET_KERNEL_MODULES  nombres de los .ko que van a /vendor/lib/modules
KERNEL_OUT := $(PRODUCT_OUT)/obj/KERNEL_OBJ
KERNEL_MODULES_OUT := $(PRODUCT_OUT)/obj/KERNEL_MODULES
BOARD_VENDOR_KERNEL_MODULES += $(addprefix $(KERNEL_MODULES_OUT)/,$(TARGET_KERNEL_MODULES))
# La firma va al final de cada .ko: con strip, MODULE_SIG_FORCE los rechazaria.
BOARD_DO_NOT_STRIP_VENDOR_MODULES := true
