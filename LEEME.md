# device/xiaomi/tucana-kernel

Regla de OpenUI para compilar el kernel de tucana dentro de `m` (DV16, 22-11-2026), con clang r522817, su
ensamblador integrado y LLD. El `BoardConfig.mk` de tucana fija `TARGET_KERNEL_SOURCE`, `TARGET_KERNEL_CONFIG`,
`TARGET_KERNEL_DTB` y `TARGET_KERNEL_MODULES`, e incluye `kernel-board.mk`. `build/tasks/kernel.mk` lo incluye
el build (`device/*/*/build/tasks/*.mk`). `m kernel` compila solo el kernel.

`m kernel-headers` instala las cabeceras UAPI en `obj/KERNEL_OBJ/usr/include` (`headers_install`), antes de
compilar el kernel; de ellas dependen los Android.mk de LA.UM.

`qti_kernel_headers` (la biblioteca de cabeceras de Soong) la da el propio kernel desde su `Android.bp`
(kernel `4aa7ec7c7`). El commit `6ab3b94` de este repo cita ese commit del kernel como `6b5fe51e3`; el
correcto es `4aa7ec7c7`.

Modulos: la receta de `Image.gz` hace tambien `modules` y `modules_install` (con `INSTALL_MOD_STRIP=1`) y
deja una copia plana de los `.ko` en `obj/KERNEL_MODULES`. `modules_install` los firma despues del strip, y la
receta falla si alguno no termina en la marca de firma (`MODULE_SIG_FORCE=y`: sin firma, el telefono lo
rechaza con -ENOKEY).

- `DEPMOD=true` en la linea de make: `modules_install` no ejecuta depmod, asi que `obj/KERNEL_OBJ/modules_stage`
  no tiene `modules.dep`. Las dependencias se miran con `modinfo -F depends`; el `modules.dep` de
  `/vendor/lib/modules` lo genera el build de Android a partir de `BOARD_VENDOR_KERNEL_MODULES`.
- La clave de firma se genera en `obj/KERNEL_OBJ/certs` y va dentro de la `Image`: `boot.img` y los `.ko`
  tienen que salir del mismo `KERNEL_OBJ`. El vermagic no delata una clave distinta.
- Los `.conf` de los techpack (`techpack/audio/config/sm6150auto.conf`) cuentan como fuentes del kernel:
  cambiarlos vuelve a lanzar la receta.

Pendiente: dtbo desde nuestras overlays, K2 en el dtb y ccache.
sign-file enlaza con el libcrypto del sistema (Ubuntu).
