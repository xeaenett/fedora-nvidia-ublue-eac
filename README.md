# Drivers NVIDIA Firmados en Fedora para Easy Anti-Cheat v2 (Fortnite)

Guía e instalación automatizada para jugadores en **Fedora tradicional** (Workstation, KDE, etc.) que quieren instalar los drivers NVIDIA oficiales pre-firmados por **Universal Blue** (`ublue kernel`) para cumplir con el requisito de firma de módulos de **Easy Anti-Cheat Linux v2 (EAC v2)** (como en *Fortnite*) con **Secure Boot activo**, sin necesidad de cambiar a Bazzite ni a una distribución inmutable.

Incluye un diagnóstico de los requisitos conocidos de **EAC v2** para comprobar que todo está correctamente configurado.

> **Aviso:** No uses esta guía en Silverblue, Kinoite, Bazzite o Bluefin; esas variantes ya traen sus propios drivers configurados.

## Compatibilidad de GPUs

Probado en una **NVIDIA RTX 5050** con **Fedora 45**, pero funciona en todas las GPUs compatibles con el driver `nvidia-open`:

| GPU | Soporte con `nvidia-open` |
| --- | --- |
| **GTX 1650 / 1660 (Turing)** | Compatible |
| **RTX 2000, RTX 3000, RTX 4000 y RTX 5000** (escritorio y portátil) | Compatible |
| **GTX 1000 (Pascal) o anteriores** | No compatible (no soportan `nvidia-open`) |

> **Advertencia de seguridad:** revisa siempre los scripts antes de ejecutarlos con `sudo`. Este proyecto descarga una imagen de contenedor desde GHCR, un archivo `.repo` de `negativo17.org`, RPM precompilados y, si hace falta, el certificado público de Universal Blue. No ejecutes versiones modificadas sin revisar antes los cambios.
>
> **Probado en Fedora Workstation 45** (kernel `7.3.11-300.fc45.x86_64`) con una **NVIDIA GeForce RTX 5050** y el driver `620.85.02`.

## ¿Por qué este proyecto?

En Fedora estándar, RPM Fusion compila el módulo NVIDIA en tu equipo con `akmods` y lo firma con una clave MOK local. Ese módulo no está firmado por Universal Blue y puede no cumplir lo que espera EAC v2 cuando Secure Boot está activo.

Este proyecto hace lo siguiente:

- Usa la imagen `ghcr.io/ublue-os/akmods-nvidia-open:main-<fedora>-<kernel>` de Universal Blue, que contiene un `kmod-nvidia` ya compilado y firmado por `ublue kernel`.
- Instala ese módulo junto con el driver de usuario y los addons de Universal Blue, usando el repositorio de `negativo17` para `nvidia-driver-selinux` y `nvidia-gpu-firmware`.
- Inscribe la clave MOK de Universal Blue si todavía no está registrada, para que el módulo cargue con Secure Boot activado.
- Comprueba con `check-eac.sh` el firmante del módulo y los requisitos de hardening que necesita EAC v2.

No está pensado para Fedora Silverblue, Kinoite ni derivadas inmutables de Universal Blue (Bluefin, Aurora, Bazzite, etc.): esas imágenes ya incluyen su propio esquema de drivers NVIDIA.

## Requisitos previos en la BIOS/UEFI

Antes de empezar, entra en la BIOS/UEFI y activa:

- **Secure Boot** activado y arranque en modo UEFI (desactiva CSM/Legacy si aparece).
- **TPM 2.0** activado (Intel PTT, AMD fTPM o un TPM discreto).
- **IOMMU** activado (Intel VT-d en plataformas Intel; AMD-Vi / IOMMU en plataformas AMD).

Guarda los cambios y comprueba el estado desde Fedora:

```bash
mokutil --sb-state
ls -l /dev/tpm*
ls /sys/kernel/iommu_groups | wc -l
```

- **¿Qué hace cada comando?** `mokutil --sb-state` indica si Secure Boot está activo; `ls -l /dev/tpm*` muestra si el TPM está presente; `ls /sys/kernel/iommu_groups | wc -l` cuenta los grupos IOMMU activos.
- **Vas por buen camino si ves:** Secure Boot habilitado, algún dispositivo `/dev/tpm0` o `/dev/tpmrm0`, y un número mayor que `0` en la última línea.

Ejemplo de una salida correcta:

```text
SecureBoot enabled
crw-rw----. 1 tss root 10, 224 dic 28 09:43 /dev/tpm0
crw-rw----. 1 tss tss 252, 65536 dic 28 09:43 /dev/tpmrm0
17
```

> La fecha y el número de grupos IOMMU (como `17` en el ejemplo) pueden variar según cada equipo; lo importante es que el número sea mayor que `0`.

### Posibles errores (si algo falta activar en BIOS/UEFI)

- **`SecureBoot disabled` o `EFI variables are not supported`:** debes activar Secure Boot y el arranque en modo UEFI en la BIOS.
- **`No existe el fichero o el directorio` (o `No such file or directory`) en `/dev/tpm*`:** debes activar TPM 2.0 (Intel PTT / AMD fTPM) en la BIOS.
- **El último comando devuelve `0`:** debes activar la virtualización IOMMU (Intel VT-d / AMD-Vi) en la BIOS.

## Instalación rápida

```bash
git clone https://github.com/xeaenett/fedora-nvidia-ublue-eac.git
cd fedora-nvidia-ublue-eac
chmod +x install.sh check-eac.sh
./install.sh
```

- **¿Qué hace cada comando?** `git clone` descarga el proyecto; `cd` entra en la carpeta; `chmod +x` da permiso de ejecución a los scripts; `./install.sh` inicia la instalación y pide `sudo` solo cuando hace falta.
- **Vas por buen camino si ves:** la descarga termina sin errores, el instalador avanza, configura los parámetros del kernel para EAC v2 y, si la clave MOK todavía no está registrada, te pide una contraseña temporal y te indica que reinicies.

No ejecutes `install.sh` como root ni con `sudo ./install.sh`: el script lo rechaza. Te pedirá `sudo` solo cuando tenga que instalar dependencias, modificar paquetes o repositorios, importar la clave MOK o configurar los parámetros del kernel con `grubby`.

### Clave MOK y primer reinicio

Si la clave MOK de Universal Blue no estaba registrada, `install.sh` te pedirá una **contraseña temporal** para `mokutil`. Anótala.

Después de que termine el script:

1. Reinicia el equipo.
2. Cuando aparezca la pantalla azul de **MOK Manager**, elige:
   `Enroll MOK` → `Continue` → `Yes` → introduce la contraseña temporal → `Reboot`.
3. Si no completas la inscripción, el módulo firmado por Universal Blue no cargará con Secure Boot activo y EAC v2 no pasará la comprobación del módulo.

> Si presionaste por error `Continue boot` en la pantalla azul de **MOK Manager**, puedes volver a solicitar el registro ejecutando `sudo mokutil --import /etc/pki/akmods/certs/akmods-ublue.der` y reiniciando el equipo.

## Verificación con `check-eac.sh`

Tras el reinicio, asegúrate de estar dentro de la carpeta del repositorio y ejecuta el diagnóstico (no necesita `sudo`):

```bash
cd ~/fedora-nvidia-ublue-eac
./check-eac.sh
```

Nota: Si clonaste el repositorio en otra ruta, entra primero a esa carpeta antes de ejecutar ./check-eac.sh. Si prefieres comprobar solo la firma del driver desde cualquier lugar, puedes ejecutar: `modinfo -F signer nvidia` (debe devolver `ublue kernel`).

- **¿Qué hace cada comando?** `./check-eac.sh` revisa la firma del módulo NVIDIA y los requisitos conocidos de EAC v2 (Secure Boot, TPM, IOMMU, lockdown, kexec y bpf).
- **Vas por buen camino si ves:** todas las comprobaciones con `[OK]` en verde, ningún `[FALTA]` en rojo y un código de salida `0`.

El script muestra cada comprobación con `[OK]` en verde o `[FALTA]` en rojo:

- Firma del módulo NVIDIA: `modinfo -F signer nvidia` debe devolver exactamente `ublue kernel`.
- Secure Boot activo (`mokutil --sb-state`).
- TPM 2.0 presente (`/dev/tpm0` o `/dev/tpmrm0`).
- IOMMU activo (`/sys/kernel/iommu_groups` o `dmesg`).
- Kernel Lockdown en modo `integrity` o `confidentiality` (`/sys/kernel/security/lockdown`).
- `kexec` deshabilitado (`kernel.kexec_load_disabled=1`).
- `bpf` activo en LSM (`/sys/kernel/security/lsm`).

Si falta alguno de los parámetros de kernel (`lockdown`, `kexec` o `bpf`), el script imprime el comando exacto de `grubby` que debes ejecutar.

`check-eac.sh` devuelve código de salida `0` si todo está OK y `1` si queda algún `[FALTA]`.

## Instalación manual (si `install.sh` falla)

Si `./install.sh` falla por algún conflicto de paquetes o si prefieres instalar todo manualmente, sigue estos pasos equivalentes a los que realiza el instalador automático.

> Si `./install.sh` falló porque ya tenías otros drivers de NVIDIA instalados (como los de RPM Fusion), ejecuta primero la sección de **Desinstalación** para dejar el sistema limpio antes de empezar el Paso 1.

### Paso 1: Activar los repositorios necesarios

```bash
curl -fsSL https://negativo17.org/repos/fedora-nvidia.repo -o /tmp/fedora-nvidia.repo
sudo install -o root -g root -m 0644 /tmp/fedora-nvidia.repo /etc/yum.repos.d/fedora-nvidia.repo
```

- **¿Qué hace esto?**: Descarga la configuración del repositorio de `negativo17` y la instala en el sistema para que `dnf` pueda encontrar los paquetes del driver.
- **Vas por buen camino si ves**: Estos dos comandos no muestran ningún mensaje si todo sale bien: solo te pedirán la contraseña de `sudo` y devolverán el cursor limpio a la terminal. El silencio en la terminal aquí significa éxito.

### Paso 2: Instalar los drivers firmados y las herramientas

```bash
sudo dnf install -y podman curl mokutil

FEDORA_VER="$(rpm -E %fedora)"
KERNEL_VER="$(uname -r)"
IMAGE="ghcr.io/ublue-os/akmods-nvidia-open:main-${FEDORA_VER}-${KERNEL_VER}"

podman pull "$IMAGE"
TMP_DIR="$(mktemp -d /tmp/ublue-nvidia.XXXXXX)"
CONTAINER_ID="$(podman create "$IMAGE")"
podman cp "${CONTAINER_ID}:/rpms/." "${TMP_DIR}/"

mapfile -t OLD_PKGS < <(
    rpm -qa --qf '%{NAME}\n' \
        | awk '$0 == "akmods" || ($0 ~ /nvidia/ && $0 != "nvidia-gpu-firmware")' \
        | sort -u
)
if (( ${#OLD_PKGS[@]} > 0 )); then
    sudo dnf remove -y --no-autoremove "${OLD_PKGS[@]}"
fi

sudo dnf install -y \
    "${TMP_DIR}"/kmods/kmod-nvidia*.rpm \
    "${TMP_DIR}"/nvidia/*.rpm \
    "${TMP_DIR}"/ublue-os/ublue-os-nvidia-addons-*.rpm \
    nvidia-driver-selinux \
    nvidia-gpu-firmware
```

- **¿Qué hace esto?**: Descarga la imagen de Universal Blue para tu Fedora y kernel, extrae los paquetes del driver NVIDIA firmado y los instala junto con las herramientas necesarias.
- **Vas por buen camino si ves**: `podman pull` muestra la descarga de capas desde `ghcr.io/ublue-os/akmods-nvidia-open...`; después, `dnf install` instala paquetes como `kmod-nvidia-...`, `nvidia-driver-...` y `ublue-os-nvidia-addons`, y termina con `¡Completado!` (o `Complete!`).

> **Si `podman pull` muestra `manifest unknown`:** Universal Blue todavía no ha compilado el módulo para esa versión tan reciente del kernel de Fedora. Espera unas horas a que publique la imagen o arranca con el kernel anterior desde GRUB y vuelve a intentarlo.

### Paso 3: Importar la clave MOK de Universal Blue

```bash
if [[ ! -f /etc/pki/akmods/certs/akmods-ublue.der ]]; then
    curl -fsSL https://raw.githubusercontent.com/ublue-os/akmods/main/certs/public_key.der -o /tmp/akmods-ublue.der
    sudo install -d -o root -g root -m 0755 /etc/pki/akmods/certs
    sudo install -o root -g root -m 0644 /tmp/akmods-ublue.der /etc/pki/akmods/certs/akmods-ublue.der
fi

sudo mokutil --import /etc/pki/akmods/certs/akmods-ublue.der
```

- **¿Qué hace esto?**: Descarga el certificado público de Universal Blue si todavía no existe en `/etc/pki/akmods/certs/akmods-ublue.der` y lo inscribe para que el driver firmado pueda cargar con Secure Boot activo.
- **Vas por buen camino si ves**: Si es la primera vez, `mokutil` te pedirá `input password:` y `input password again:`; escribe y confirma una contraseña temporal y anótala, porque la usarás en la pantalla azul de **MOK Manager** al reiniciar. Si la clave ya estaba registrada, verás un mensaje como `SKIP: /etc/pki/akmods/certs/akmods-ublue.der is already enrolled`, lo cual también es correcto y significa que no necesitas hacer nada en MOK Manager durante el reinicio.

### Paso 4: Aplicar los parámetros del kernel y sysctl para EAC v2

Estos son los mismos parámetros que `install.sh` configura automáticamente durante la instalación rápida. Si realizas la instalación manual, aplícalos con los siguientes comandos; también puedes usarlos si `./check-eac.sh` marca `[FALTA]` en `lockdown`, `kexec` o `bpf`.

```bash
sudo grubby --update-kernel=ALL --args="lockdown=integrity sysctl.kernel.kexec_load_disabled=1"

LSM_ACTUAL="$(cat /sys/kernel/security/lsm 2>/dev/null || echo 'lockdown,capability,landlock,yama,selinux')"
if [[ ",${LSM_ACTUAL}," != *",bpf,"* ]]; then
    sudo grubby --update-kernel=ALL --args="lsm=${LSM_ACTUAL},bpf"
fi
```

- **¿Qué hace esto?**: Añade al arranque del kernel las opciones de seguridad `lockdown`, `kexec` deshabilitado y `bpf` que necesita EAC v2.
- **Vas por buen camino si ves**: Los comandos de `grubby` terminan sin mensajes de error; tras reiniciar, el parámetro `sysctl` aplicado mostrará `kernel.kexec_load_disabled = 1`.

### Paso 5: Reiniciar y verificar

Cuando el equipo se reinicie, en la pantalla azul de **MOK Manager** elige `Enroll MOK` → `Continue` → `Yes` → introduce la contraseña temporal → `Reboot`. Cuando vuelvas a iniciar sesión, entra en la carpeta del repositorio y ejecuta la verificación:

```bash
reboot

# Cuando vuelvas a iniciar sesión después de MOK Manager:
cd ~/fedora-nvidia-ublue-eac
./check-eac.sh
```

- **¿Qué hace esto?**: Reinicia el equipo para activar el driver firmado y después ejecuta la comprobación final de los requisitos de EAC v2 desde la carpeta del repositorio.
- **Vas por buen camino si ves**: Completas el flujo de la pantalla azul de **MOK Manager** (`Enroll MOK` → `Continue` → `Yes` → contraseña temporal → `Reboot`) sin errores y `./check-eac.sh` muestra todas las comprobaciones con `[OK]`, ningún `[FALTA]` y el resultado final `Todos los requisitos comprobados están OK (7/7).`.

<details>
<summary><strong>Detalles técnicos y solución de problemas</strong></summary>

### Qué hace `install.sh` paso a paso

1. Detecta dinámicamente `FEDORA_VER` con `rpm -E %fedora` y `KERNEL_VER` con `uname -r`.
2. Comprueba que `podman`, `curl` y `mokutil` estén instalados; si falta alguno, lo instala con `dnf`.
3. Comprueba con `podman pull` que exista la imagen exacta `ghcr.io/ublue-os/akmods-nvidia-open:main-${FEDORA_VER}-${KERNEL_VER}`. Si no existe, muestra un error claro y sale **sin eliminar drivers ni tocar repositorios**.
4. Extrae `/rpms` de la imagen a un directorio temporal seguro `/tmp/ublue-nvidia.XXXXXX` (se borra automáticamente al terminar, también si hay un error).
5. Elimina los paquetes previos que contengan `nvidia` y el paquete `akmods`, solo si están instalados. **No elimina `nvidia-gpu-firmware`** en este paso.
6. Descarga `https://negativo17.org/repos/fedora-nvidia.repo` con `curl -fsSL` y lo instala en `/etc/yum.repos.d/fedora-nvidia.repo`.
7. Instala con `sudo dnf install -y` los RPM de `kmods/kmod-nvidia*.rpm`, `nvidia/*.rpm`, `ublue-os/ublue-os-nvidia-addons-*.rpm`, `nvidia-driver-selinux` y `nvidia-gpu-firmware`.
8. Comprueba con `mokutil --list-enrolled` si la clave MOK de Universal Blue ya está registrada. Si no lo está, ejecuta `sudo mokutil --import /etc/pki/akmods/certs/akmods-ublue.der` y te explica cómo completar MOK Manager.
9. Comprueba con `grubby --info=DEFAULT` y `/sys/kernel/security/lsm` si faltan `lockdown=integrity`, `sysctl.kernel.kexec_load_disabled=1` o `bpf` en `lsm`, y añade los que falten a todos los kernels con `sudo grubby --update-kernel=ALL --args=...` para que se apliquen al reiniciar.

El asistente `ublue-os-nvidia-addons` ya no incluye el archivo `akmods-ublue.der`; si no existe en `/etc/pki/akmods/certs/`, `install.sh` descarga el certificado público oficial desde el repositorio `ublue-os/akmods` antes de importarlo.

### Si todavía no hay imagen para tu kernel

**«Universal Blue todavía no tiene un build para tu kernel exacto»**: la imagen se publica para una versión de kernel concreta. Si acabas de actualizar el kernel, espera a que Universal Blue publique el build para esa versión o arranca con el kernel anterior desde GRUB y vuelve a ejecutar `./install.sh`. El script no modifica el sistema antes de comprobar la imagen.

### Actualizaciones de kernel

Cada nuevo kernel necesita su propia imagen de Universal Blue y, por tanto, volver a ejecutar `./install.sh` después de arrancar con él. Si la imagen aún no existe, el script se detiene sin romper la instalación actual.

### Otros problemas

- **El módulo no carga tras reiniciar**: comprueba que completaste `Enroll MOK` en MOK Manager y que Secure Boot sigue activo. Verifica con `modinfo -F signer nvidia` y `./check-eac.sh`.
- **`[FALTA]` en Secure Boot, TPM 2.0 o IOMMU**: normalmente se corrige en la BIOS/UEFI. Activa Secure Boot, TPM 2.0 y VT-d/AMD-Vi según tu placa.
- **`[FALTA]` en Lockdown, kexec o bpf**: ejecuta el comando de `grubby` que imprime `check-eac.sh`, reinicia y vuelve a comprobar. Por ejemplo:

  ```bash
  sudo grubby --update-kernel=ALL --args="lockdown=integrity sysctl.kernel.kexec_load_disabled=1"
  ```

  El comando solo incluye los argumentos que falten en tu sistema. Después de ejecutarlo, reinicia y vuelve a lanzar `./check-eac.sh`.
- **Alcance de EAC v2**: EAC v2 y los requisitos que aplica pueden cambiar. `check-eac.sh` verifica los requisitos conocidos, pero no garantiza que un juego concreto funcione.

</details>

## Desinstalación

Si quieres revertir la instalación y dejar el sistema como estaba:

1. Elimina los paquetes de NVIDIA/akmods instalados (se conserva `nvidia-gpu-firmware`):

   ```bash
   mapfile -t NV_PKGS < <(
       rpm -qa --qf '%{NAME}\n' \
           | awk '$0 == "akmods" || ($0 ~ /nvidia/ && $0 != "nvidia-gpu-firmware")' \
           | sort -u
   )
   if (( ${#NV_PKGS[@]} > 0 )); then
       sudo dnf remove -y --no-autoremove "${NV_PKGS[@]}"
   fi
   ```

2. Elimina el repositorio de `negativo17`:

   ```bash
   sudo rm -f /etc/yum.repos.d/fedora-nvidia.repo
   ```

3. Revierte los parámetros del kernel que añadió `install.sh` para EAC v2:

   ```bash
   sudo grubby --update-kernel=ALL --remove-args="lockdown=integrity sysctl.kernel.kexec_load_disabled=1"

   LSM_ACTUAL="$(cat /sys/kernel/security/lsm 2>/dev/null || true)"
   LSM_ACTUAL="${LSM_ACTUAL//,bpf/}"
   LSM_ACTUAL="${LSM_ACTUAL#bpf,}"
   LSM_ACTUAL="${LSM_ACTUAL%bpf}"
   sudo grubby --update-kernel=ALL --remove-args="lsm=${LSM_ACTUAL},bpf"
   ```

   > Si el argumento `lsm` no coincide exactamente (por ejemplo, si lo modificaste a mano), consulta la línea `args=` con `sudo grubby --info=ALL` y elimina el valor exacto con `sudo grubby --update-kernel=ALL --remove-args="..."`.

4. Si también quieres eliminar el certificado MOK instalado, solicítalo antes de borrar el archivo y completa el proceso en MOK Manager al reiniciar:

   ```bash
   sudo mokutil --delete /etc/pki/akmods/certs/akmods-ublue.der
   sudo rm -f /etc/pki/akmods/certs/akmods-ublue.der
   ```

5. Reinicia el equipo para aplicar los cambios:

   ```bash
   reboot
   ```

## Licencia

Distribuido bajo la licencia [MIT](LICENSE).
