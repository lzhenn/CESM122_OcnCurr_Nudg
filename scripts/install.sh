#!/usr/bin/env bash
#
# install.sh
# Install the ocean current nudging module into a CESM 1.2.2 case.
#
# What it does:
#   1. Copy baroclinic.F90 from the CESM tree into $CASE_ROOT/SourceMods/src.pop2/
#   2. Apply patches/baroclinic.F90.patch to that copy
#   3. Copy src/forcing_ocncurr.F90 into the same SourceMods directory
#   4. Drop an example namelist into $CASE_ROOT/run/ocn_curr_nudge_in
#
# Usage:
#   CESM_ROOT=/path/to/cesm1_2_2 \
#   CASE_ROOT=/path/to/your_case \
#   bash install.sh
#
# After this, build and run your case as usual. Edit the namelist to point to
# your climatology netCDF, then (re)start the run.
#

set -euo pipefail

: "${CESM_ROOT:?set CESM_ROOT to the root of your CESM 1.2.2 tree}"
: "${CASE_ROOT:?set CASE_ROOT to the root of your CESM case directory}"

SCRIPT_DIR="$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )"
REPO_ROOT="$( cd -- "${SCRIPT_DIR}/.." &> /dev/null && pwd )"

SRC_BCLIN="${CESM_ROOT}/models/ocn/pop2/source/baroclinic.F90"
DST_SRCDIR="${CASE_ROOT}/SourceMods/src.pop2"
PATCH_FILE="${REPO_ROOT}/patches/baroclinic.F90.patch"
MODULE_FILE="${REPO_ROOT}/src/forcing_ocncurr.F90"
NAMELIST_FILE="${REPO_ROOT}/examples/ocn_curr_nudge_in"

if [[ ! -f "${SRC_BCLIN}" ]]; then
    echo "ERROR: original baroclinic.F90 not found at:" >&2
    echo "       ${SRC_BCLIN}"                          >&2
    echo "Check that CESM_ROOT points to your cesm1_2_2 tree." >&2
    exit 1
fi

if [[ ! -d "${CASE_ROOT}" ]]; then
    echo "ERROR: case directory not found: ${CASE_ROOT}" >&2
    exit 1
fi

mkdir -p "${DST_SRCDIR}"
mkdir -p "${CASE_ROOT}/run"

echo "==> Copying baroclinic.F90 -> ${DST_SRCDIR}/"
cp "${SRC_BCLIN}" "${DST_SRCDIR}/baroclinic.F90"

echo "==> Applying patch: ${PATCH_FILE}"
( cd "${DST_SRCDIR}" && patch -p0 < "${PATCH_FILE}" ) || {
    echo "ERROR: patch failed. Your baroclinic.F90 may differ from the CESM 1.2.2" >&2
    echo "       reference used to build this patch. Apply the three hunks"       >&2
    echo "       described in patches/baroclinic.F90.patch manually."             >&2
    exit 1
}

echo "==> Copying forcing_ocncurr.F90 -> ${DST_SRCDIR}/"
cp "${MODULE_FILE}" "${DST_SRCDIR}/forcing_ocncurr.F90"

if [[ ! -f "${CASE_ROOT}/run/ocn_curr_nudge_in" ]]; then
    echo "==> Installing example namelist -> ${CASE_ROOT}/run/ocn_curr_nudge_in"
    cp "${NAMELIST_FILE}" "${CASE_ROOT}/run/ocn_curr_nudge_in"
else
    echo "==> ${CASE_ROOT}/run/ocn_curr_nudge_in already exists (kept)"
fi

cat <<EOF

Install complete.

Next steps:
  1. Edit ${CASE_ROOT}/run/ocn_curr_nudge_in
       - set curr_nudge_file to the absolute path of your climatology netCDF
       - adjust region / tau as desired
  2. Rebuild the case:   ${CASE_ROOT}/*.build
  3. Submit or run:      ${CASE_ROOT}/*.run  (or *.submit)

Verify initialization by grep'ing the ocean log for:
    "Ocean current nudging ENABLED"

EOF
