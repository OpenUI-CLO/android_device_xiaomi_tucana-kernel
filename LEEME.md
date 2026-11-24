# device/xiaomi/tucana-kernel

Regla de OpenUI para compilar el kernel de tucana dentro de `m` (DV16, 22-11-2026), con clang r522817, su
ensamblador integrado y LLD. El `BoardConfig.mk` de tucana fija `TARGET_KERNEL_SOURCE`, `TARGET_KERNEL_CONFIG`,
`TARGET_KERNEL_DTB` y `TARGET_KERNEL_MODULES`, e incluye `kernel-board.mk`. `build/tasks/kernel.mk` lo incluye
el build (`device/*/*/build/tasks/*.mk`). `m kernel` compila solo el kernel.

`m kernel-headers` instala las cabeceras UAPI en `obj/KERNEL_OBJ/usr/include` (`headers_install`), antes de
compilar el kernel; de ellas dependen los Android.mk de LA.UM.

Pendiente: dtbo desde nuestras overlays, `qti_kernel_headers` (la biblioteca de cabeceras de Soong), K2 en el dtb
y ccache.
sign-file enlaza con el libcrypto del sistema (Ubuntu).
