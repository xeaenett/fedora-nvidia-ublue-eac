#!/usr/bin/env bash
#
# check-eac.sh - Diagnóstico de solo lectura (sin sudo) de los requisitos
# conocidos de Easy Anti-Cheat Linux v2 (EAC v2) en Fedora Workstation:
#   - módulo NVIDIA firmado por "ublue kernel"
#   - Secure Boot activo
#   - TPM 2.0 presente
#   - IOMMU activo
#   - Kernel Lockdown en integrity/confidentiality
#   - kexec deshabilitado
#   - LSM bpf activo
#
# Devuelve 0 si todo está OK y 1 si falta algún requisito.

set -uo pipefail

# Colores siempre activos: [OK] en verde y [FALTA] en rojo.
GREEN=$'\033[0;32m'
RED=$'\033[0;31m'
BOLD=$'\033[1m'
RESET=$'\033[0m'

ok_count=0
fail_count=0
missing_kernel_checks=()
missing_kernel_args=()

ok() {
    printf '%s[OK]%s    %s\n' "$GREEN" "$RESET" "$1"
    ok_count=$((ok_count + 1))
}

fail() {
    printf '%s[FALTA]%s %s\n' "$RED" "$RESET" "$1"
    fail_count=$((fail_count + 1))
}

printf '%sDiagnóstico de requisitos para Easy Anti-Cheat Linux v2 (EAC v2)%s\n\n' "$BOLD" "$RESET"

# 1. Firma del módulo NVIDIA -------------------------------------------------

signer="$(modinfo -F signer nvidia 2>/dev/null || true)"
if [[ "$signer" == "ublue kernel" ]]; then
    ok "Firma del módulo NVIDIA: ublue kernel"
elif [[ -z "$signer" ]]; then
    fail "Firma del módulo NVIDIA: no se pudo obtener (¿driver NVIDIA instalado?)"
else
    fail "Firma del módulo NVIDIA: '${signer}' (se esperaba 'ublue kernel')"
fi

# 2. Secure Boot -------------------------------------------------------------

if command -v mokutil >/dev/null 2>&1; then
    sb_state="$(LC_ALL=C mokutil --sb-state 2>&1 || true)"
    sb_first_line="${sb_state%%$'\n'*}"
    if grep -q "SecureBoot enabled" <<<"$sb_state"; then
        ok "Secure Boot activo"
    else
        fail "Secure Boot no está activo (${sb_first_line:-sin respuesta de mokutil})"
    fi
else
    fail "Secure Boot: mokutil no está instalado"
fi

# 3. TPM 2.0 -----------------------------------------------------------------

tpm_dev=""
for dev in /dev/tpmrm0 /dev/tpm0; do
    if [[ -e "$dev" ]]; then
        tpm_dev="$dev"
        break
    fi
done

if [[ -n "$tpm_dev" ]]; then
    tpm_major=""
    if [[ -r /sys/class/tpm/tpm0/tpm_version_major ]]; then
        tpm_major="$(cat /sys/class/tpm/tpm0/tpm_version_major 2>/dev/null || true)"
    fi
    if [[ -z "$tpm_major" || "$tpm_major" == "2" ]]; then
        ok "TPM 2.0 presente (${tpm_dev})"
    else
        fail "TPM presente (${tpm_dev}), pero no es TPM 2.0 (versión ${tpm_major})"
    fi
else
    fail "TPM 2.0 no detectado (no existe /dev/tpm0 ni /dev/tpmrm0)"
fi

# 4. IOMMU -------------------------------------------------------------------

iommu_groups=0
if [[ -d /sys/kernel/iommu_groups ]]; then
    for group in /sys/kernel/iommu_groups/*; do
        if [[ -e "$group" ]]; then
            iommu_groups=$((iommu_groups + 1))
        fi
    done
fi

if (( iommu_groups > 0 )); then
    ok "IOMMU activo (${iommu_groups} grupos en /sys/kernel/iommu_groups)"
else
    iommu_dmesg=""
    if command -v dmesg >/dev/null 2>&1; then
        iommu_dmesg="$(dmesg 2>/dev/null | grep -iE 'IOMMU enabled|DMAR:.*IOMMU|AMD-Vi:.*IOMMU' | head -n 1 || true)"
    fi
    if [[ -n "$iommu_dmesg" ]]; then
        ok "IOMMU activo (detectado en dmesg)"
    else
        fail "IOMMU no detectado (sin grupos en /sys/kernel/iommu_groups ni rastro en dmesg)"
    fi
fi

# 5. Kernel Lockdown ---------------------------------------------------------

lockdown_file="/sys/kernel/security/lockdown"
if [[ -r "$lockdown_file" ]]; then
    lockdown_raw="$(cat "$lockdown_file" 2>/dev/null || true)"
    if [[ "$lockdown_raw" == *"[integrity]"* || "$lockdown_raw" == *"[confidentiality]"* ]]; then
        ok "Kernel Lockdown activo (${lockdown_raw})"
    else
        fail "Kernel Lockdown no está en modo integrity ni confidentiality (${lockdown_raw:-desconocido})"
        missing_kernel_checks+=("lockdown")
        missing_kernel_args+=("lockdown=integrity")
    fi
else
    fail "Kernel Lockdown no disponible (${lockdown_file} no existe o no es legible)"
    missing_kernel_checks+=("lockdown")
    missing_kernel_args+=("lockdown=integrity")
fi

# 6. kexec deshabilitado -----------------------------------------------------

kexec_disabled="$(sysctl -n kernel.kexec_load_disabled 2>/dev/null || true)"
if [[ -z "$kexec_disabled" && -r /proc/sys/kernel/kexec_load_disabled ]]; then
    kexec_disabled="$(cat /proc/sys/kernel/kexec_load_disabled 2>/dev/null || true)"
fi

if [[ "$kexec_disabled" == "1" ]]; then
    ok "kexec deshabilitado (kernel.kexec_load_disabled=1)"
else
    fail "kexec no está deshabilitado (kernel.kexec_load_disabled=${kexec_disabled:-desconocido}; se esperaba 1)"
    missing_kernel_checks+=("kexec")
    missing_kernel_args+=("sysctl.kernel.kexec_load_disabled=1")
fi

# 7. BPF en LSM --------------------------------------------------------------

lsm_raw="$(cat /sys/kernel/security/lsm 2>/dev/null || true)"
if [[ ",${lsm_raw}," == *",bpf,"* ]]; then
    ok "BPF activo en LSM (${lsm_raw})"
else
    fail "BPF no está activo en LSM (${lsm_raw:-lista de LSM no disponible})"
    missing_kernel_checks+=("bpf")
    if [[ -n "$lsm_raw" ]]; then
        missing_kernel_args+=("lsm=${lsm_raw},bpf")
    else
        missing_kernel_args+=("lsm=lockdown,capability,landlock,yama,selinux,bpf")
    fi
fi

# Resumen y sugerencia de grubby --------------------------------------------

echo
if (( fail_count == 0 )); then
    printf '%sTodos los requisitos comprobados están OK (%d/%d).%s\n' "$GREEN" "$ok_count" "$ok_count" "$RESET"
    exit 0
fi

printf '%sResultado: %d comprobaciones OK, %d con FALTA.%s\n' "$RED" "$ok_count" "$fail_count" "$RESET"

if (( ${#missing_kernel_args[@]} > 0 )); then
    missing_list="$(printf '%s, ' "${missing_kernel_checks[@]}")"
    missing_list="${missing_list%, }"
    printf '\n%sParámetros de kernel pendientes:%s %s\n\n' "$BOLD" "$RESET" "$missing_list"
    printf '%sPara corregirlos, ejecuta:%s\n\n' "$BOLD" "$RESET"
    printf '  sudo grubby --update-kernel=ALL --args="%s"\n\n' "${missing_kernel_args[*]}"
    printf 'Después, reinicia el equipo y vuelve a ejecutar ./check-eac.sh.\n'
else
    printf '\nLos parámetros de kernel (lockdown, kexec y bpf) son correctos.\n'
    printf 'Los FALTA restantes dependen de la BIOS/UEFI, del driver NVIDIA o de la instalación.\n'
fi

exit 1
