#!/usr/bin/env bash
#
# install.sh - Instala en Fedora Workstation los drivers NVIDIA pre-firmados
# por Universal Blue (módulo con signer "ublue kernel") usando la imagen
# ghcr.io/ublue-os/akmods-nvidia-open correspondiente a la versión exacta
# de Fedora y del kernel en ejecución.
#
# No ejecutar como root: pide sudo solo para las acciones que lo necesitan.

set -euo pipefail

readonly REPO_URL="https://negativo17.org/repos/fedora-nvidia.repo"
readonly REPO_FILE="/etc/yum.repos.d/fedora-nvidia.repo"
readonly MOK_CERT="/etc/pki/akmods/certs/akmods-ublue.der"
readonly MOK_CERT_URL="https://raw.githubusercontent.com/ublue-os/akmods/main/certs/public_key.der"

if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
    C_RESET=$'\033[0m'
    C_INFO=$'\033[1;34m'
    C_OK=$'\033[1;32m'
    C_WARN=$'\033[1;33m'
    C_ERR=$'\033[1;31m'
else
    C_RESET=""
    C_INFO=""
    C_OK=""
    C_WARN=""
    C_ERR=""
fi

info() { printf '%s==>%s %s\n' "$C_INFO" "$C_RESET" "$*"; }
ok()   { printf '%s[OK]%s %s\n' "$C_OK" "$C_RESET" "$*"; }
warn() { printf '%s[AVISO]%s %s\n' "$C_WARN" "$C_RESET" "$*"; }
error() { printf '%s[ERROR]%s %s\n' "$C_ERR" "$C_RESET" "$*" >&2; }

# ---------------------------------------------------------------------------
# Comprobaciones previas (sin privilegios)
# ---------------------------------------------------------------------------

if (( EUID == 0 )); then
    error "No ejecutes este script como root ni con sudo."
    echo "Ejecútalo como tu usuario normal: ./install.sh" >&2
    echo "El script pedirá sudo solo cuando haga falta." >&2
    exit 1
fi

if ! command -v sudo >/dev/null 2>&1; then
    error "No se encontró 'sudo'. Instálalo o ejecuta el script desde una cuenta con sudo."
    exit 1
fi

if ! command -v rpm >/dev/null 2>&1; then
    error "No se encontró 'rpm'. Este script debe ejecutarse en Fedora Workstation."
    exit 1
fi

FEDORA_VER="$(rpm -E %fedora)"
KERNEL_VER="$(uname -r)"

if [[ ! "$FEDORA_VER" =~ ^[0-9]+$ ]]; then
    error "No se pudo detectar la versión de Fedora (rpm -E %fedora devolvió: '${FEDORA_VER}')."
    exit 1
fi

if [[ -z "$KERNEL_VER" ]]; then
    error "No se pudo detectar la versión del kernel con uname -r."
    exit 1
fi

IMAGE="ghcr.io/ublue-os/akmods-nvidia-open:main-${FEDORA_VER}-${KERNEL_VER}"

info "Sistema detectado: Fedora ${FEDORA_VER}, kernel ${KERNEL_VER}"

# ---------------------------------------------------------------------------
# Dependencias: podman, curl y mokutil
# ---------------------------------------------------------------------------

MISSING_PKGS=()
for tool in podman curl mokutil; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        MISSING_PKGS+=("$tool")
    fi
done

if (( ${#MISSING_PKGS[@]} > 0 )); then
    info "Instalando dependencias que faltan: ${MISSING_PKGS[*]}"
    sudo dnf install -y "${MISSING_PKGS[@]}"

    for tool in "${MISSING_PKGS[@]}"; do
        if ! command -v "$tool" >/dev/null 2>&1; then
            error "La dependencia '${tool}' sigue sin estar disponible después de instalarla."
            exit 1
        fi
    done
fi

# ---------------------------------------------------------------------------
# Comprobar la imagen ANTES de tocar paquetes o repositorios del sistema.
# Así, si Universal Blue aún no ha publicado el build para este kernel,
# el sistema queda intacto.
# ---------------------------------------------------------------------------

info "Comprobando y descargando la imagen de Universal Blue:"
echo "    ${IMAGE}"

if ! podman pull "$IMAGE"; then
    echo >&2
    error "Universal Blue todavía no tiene un build para tu kernel exacto."
    cat >&2 <<EOF

La imagen esperada es:
    ${IMAGE}

No se han eliminado drivers ni se ha modificado ningún repositorio.
Esto suele pasar justo después de actualizar el kernel: espera a que
Universal Blue publique el build para ${KERNEL_VER} o arranca con un
kernel anterior y vuelve a ejecutar ./install.sh.

También puede ser un fallo de red o de acceso a ghcr.io; en ese caso,
comprueba tu conexión y vuelve a intentarlo.
EOF
    exit 1
fi

# ---------------------------------------------------------------------------
# Extraer /rpms de la imagen a un directorio temporal seguro
# ---------------------------------------------------------------------------

TMP_DIR="$(mktemp -d /tmp/ublue-nvidia.XXXXXX)"
CONTAINER_ID=""

cleanup() {
    local status=$?
    trap - EXIT INT TERM

    if [[ -n "${CONTAINER_ID:-}" ]]; then
        podman rm -f "$CONTAINER_ID" >/dev/null 2>&1 || true
    fi

    case "${TMP_DIR:-}" in
        /tmp/ublue-nvidia.*)
            if [[ -d "$TMP_DIR" ]]; then
                rm -rf -- "$TMP_DIR"
            fi
            ;;
    esac

    exit "$status"
}

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

info "Extrayendo /rpms en ${TMP_DIR}"
CONTAINER_ID="$(podman create "$IMAGE")"
podman cp "${CONTAINER_ID}:/rpms/." "${TMP_DIR}/"

shopt -s nullglob
KMOD_RPMS=("${TMP_DIR}"/kmods/kmod-nvidia*.rpm)
NVIDIA_RPMS=("${TMP_DIR}"/nvidia/*.rpm)
ADDONS_RPMS=("${TMP_DIR}"/ublue-os/ublue-os-nvidia-addons-*.rpm)
shopt -u nullglob

if (( ${#KMOD_RPMS[@]} == 0 )); then
    error "La imagen no contiene ningún RPM en /rpms/kmods/kmod-nvidia*.rpm."
    exit 1
fi

if (( ${#NVIDIA_RPMS[@]} == 0 )); then
    error "La imagen no contiene ningún RPM en /rpms/nvidia/*.rpm."
    exit 1
fi

if (( ${#ADDONS_RPMS[@]} == 0 )); then
    error "La imagen no contiene ningún RPM en /rpms/ublue-os/ublue-os-nvidia-addons-*.rpm."
    exit 1
fi

# Descargar el repositorio a un archivo temporal y validarlo antes de
# instalarlo con sudo.
REPO_TMP="${TMP_DIR}/fedora-nvidia.repo"
info "Descargando la configuración del repositorio de negativo17..."
if ! curl -fsSL "$REPO_URL" -o "$REPO_TMP"; then
    error "No se pudo descargar ${REPO_URL}."
    exit 1
fi

if ! grep -q '^\[fedora-nvidia\]' "$REPO_TMP"; then
    error "El archivo descargado de negativo17 no contiene la sección [fedora-nvidia]."
    exit 1
fi

# ---------------------------------------------------------------------------
# Eliminar paquetes previos de NVIDIA / akmods (solo si están instalados)
# ---------------------------------------------------------------------------

mapfile -t OLD_PKGS < <(
    rpm -qa --qf '%{NAME}\n' \
        | awk '$0 == "akmods" || ($0 ~ /nvidia/ && $0 != "nvidia-gpu-firmware")' \
        | sort -u
)

if (( ${#OLD_PKGS[@]} > 0 )); then
    info "Eliminando paquetes previos de NVIDIA/akmods (se conserva nvidia-gpu-firmware):"
    printf '    %s\n' "${OLD_PKGS[@]}"
    # --no-autoremove evita que dnf se lleve por dependencias a
    # nvidia-gpu-firmware, que se conserva hasta la instalación final.
    sudo dnf remove -y --no-autoremove "${OLD_PKGS[@]}"
else
    info "No hay paquetes NVIDIA/akmods previos que eliminar."
fi

# ---------------------------------------------------------------------------
# Configurar repositorio de negativo17 e instalar los RPM extraídos
# ---------------------------------------------------------------------------

info "Configurando el repositorio de negativo17 en ${REPO_FILE}"
sudo install -o root -g root -m 0644 "$REPO_TMP" "$REPO_FILE"

info "Instalando el módulo pre-firmado, el driver NVIDIA y los addons de Universal Blue..."
sudo dnf install -y \
    "${KMOD_RPMS[@]}" \
    "${NVIDIA_RPMS[@]}" \
    "${ADDONS_RPMS[@]}" \
    nvidia-driver-selinux \
    nvidia-gpu-firmware

# ---------------------------------------------------------------------------
# Clave MOK: comprobar, importar si hace falta y recordar el reinicio
# ---------------------------------------------------------------------------

MOK_ALREADY_ENROLLED=0

info "Comprobando si la clave MOK de Universal Blue ya está registrada..."
# Se captura la salida antes de grep para evitar un SIGPIPE en mokutil si
# grep -q encuentra "ublue" pronto (pipefail lo interpretaría como fallo).
MOK_ENROLLED_OUTPUT="$(mokutil --list-enrolled 2>/dev/null || true)"
if grep -qi "ublue" <<<"$MOK_ENROLLED_OUTPUT"; then
    MOK_ALREADY_ENROLLED=1
    ok "La clave MOK de Universal Blue ya está registrada."
else
    warn "La clave MOK de Universal Blue no está registrada."

    # ublue-os-nvidia-addons ya no incluye el certificado MOK. Si no existe
    # (por ejemplo, en una instalación limpia), se descarga el certificado
    # público oficial de Universal Blue antes de importarlo.
    if [[ ! -f "$MOK_CERT" ]]; then
        warn "No existe ${MOK_CERT}; se descargará el certificado oficial de Universal Blue."
        MOK_CERT_TMP="${TMP_DIR}/akmods-ublue.der"

        if ! curl -fsSL "$MOK_CERT_URL" -o "$MOK_CERT_TMP"; then
            error "No se pudo descargar el certificado MOK desde ${MOK_CERT_URL}."
            exit 1
        fi

        if command -v openssl >/dev/null 2>&1; then
            if ! openssl x509 -inform DER -in "$MOK_CERT_TMP" -noout >/dev/null 2>&1; then
                error "El archivo descargado no es un certificado X.509 DER válido."
                exit 1
            fi
        fi

        sudo install -d -o root -g root -m 0755 "$(dirname "$MOK_CERT")"
        sudo install -o root -g root -m 0644 "$MOK_CERT_TMP" "$MOK_CERT"
        ok "Certificado MOK instalado en ${MOK_CERT}"
    fi

    echo
    echo "Se ejecutará el siguiente comando para inscribir la clave MOK:"
    echo
    echo "    sudo mokutil --import ${MOK_CERT}"
    echo
    echo "mokutil te pedirá una contraseña temporal (y su confirmación)."
    echo "Anótala: la necesitarás en MOK Manager al reiniciar."
    echo

    if ! sudo mokutil --import "$MOK_CERT"; then
        error "No se pudo importar la clave MOK. Si ya había una solicitud pendiente, reinicia y completa MOK Manager."
        exit 1
    fi
fi

# ---------------------------------------------------------------------------
# Parámetros del kernel necesarios para EAC v2 (lockdown, kexec y bpf en LSM)
# ---------------------------------------------------------------------------

info "Comprobando los parámetros del kernel necesarios para EAC v2..."

GRUBBY_INFO="$(sudo grubby --info=DEFAULT 2>/dev/null || true)"
KERNEL_ARGS_MISSING=()

if ! grep -qE '(^|[[:space:]"])lockdown=integrity([[:space:]"]|$)' <<<"$GRUBBY_INFO"; then
    KERNEL_ARGS_MISSING+=("lockdown=integrity")
fi

if ! grep -qE '(^|[[:space:]"])sysctl\.kernel\.kexec_load_disabled=1([[:space:]"]|$)' <<<"$GRUBBY_INFO"; then
    KERNEL_ARGS_MISSING+=("sysctl.kernel.kexec_load_disabled=1")
fi

LSM_ACTUAL="$(cat /sys/kernel/security/lsm 2>/dev/null || true)"
if [[ ",${LSM_ACTUAL}," != *",bpf,"* ]]; then
    LSM_ACTUAL="${LSM_ACTUAL:-lockdown,capability,landlock,yama,selinux}"
    KERNEL_ARGS_MISSING+=("lsm=${LSM_ACTUAL},bpf")
fi

if (( ${#KERNEL_ARGS_MISSING[@]} > 0 )); then
    info "Agregando parámetros del kernel para EAC v2: ${KERNEL_ARGS_MISSING[*]}"
    sudo grubby --update-kernel=ALL --args="${KERNEL_ARGS_MISSING[*]}"
    ok "Parámetros del kernel para EAC v2 configurados; se aplicarán al reiniciar."
else
    ok "Los parámetros del kernel para EAC v2 ya estaban configurados."
fi

echo
ok "Instalación de los RPM completada."
if (( MOK_ALREADY_ENROLLED == 1 )); then
    echo "Reinicia el equipo para cargar el nuevo módulo NVIDIA."
else
    echo "Reinicia el equipo y completa la inscripción de la clave en MOK Manager"
    echo "(Enroll MOK -> Continue -> Yes -> introduce la contraseña temporal -> Reboot)."
fi
echo "Después del reinicio, verifica el estado con: ./check-eac.sh"
