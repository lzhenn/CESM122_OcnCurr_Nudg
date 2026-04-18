#!/usr/bin/env bash
#
# run_example.sh
# End-to-end sanity test of the nudging module, assuming:
#   * A working CESM 1.2.2 B-compset case is already created and built at $CASE_NUDGE.
#   * A matching control case (same compset/grid/compile config, no nudging) exists at $CASE_CTRL.
#   * The install.sh step has already been run against $CASE_NUDGE.
#
# This script:
#   1. Generates a uniform U=20 cm/s climatology netCDF.
#   2. Writes ocn_curr_nudge_in into both case run dirs (enabled in nudge, disabled in ctrl).
#   3. Configures both cases for a 3-month cold-start run.
#   4. Launches both runs sequentially.
#   5. Runs verify_nudging.py on the archived output.
#
# Edit the variables in the CONFIG block below before running.
#

set -euo pipefail

# ================== CONFIG ==================
CASE_CTRL="${CASE_CTRL:-/path/to/your/b1850_ctrl}"
CASE_NUDGE="${CASE_NUDGE:-/path/to/your/b1850_nudge}"

# POP grid dimensions (gx1v6 defaults). Adjust for other grids.
NLON="${NLON:-320}"
NLAT="${NLAT:-384}"

# Climatology output (must be readable by the model at run time)
CLIM_FILE="${CLIM_FILE:-/path/to/inputdata/ocn_curr_nudge_u20.nc}"

# Target region + timescale
TAU_DAYS="${TAU_DAYS:-30.0}"
LON_W="${LON_W:-100.0}"
LON_E="${LON_E:-160.0}"
LAT_S="${LAT_S:--20.0}"
LAT_N="${LAT_N:-15.0}"
BUFFER_DEG="${BUFFER_DEG:-5.0}"

# Analysis output dir (host-side)
OUTDIR="${OUTDIR:-./output}"
# ================== /CONFIG ==================

SCRIPT_DIR="$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )"

# --- 1. make uniform U=20 cm/s climatology ---
echo "==> Generating climatology: $CLIM_FILE"
python "$SCRIPT_DIR/make_uniform_clim.py" \
    --u 20 --v 0 --nlon "$NLON" --nlat "$NLAT" --outfile "$CLIM_FILE"

# --- 2. write namelists ---
echo "==> Writing ctrl namelist (nudging OFF)"
cat > "$CASE_CTRL/run/ocn_curr_nudge_in" <<EOF
&ocn_curr_nudge_nml
  lcurr_nudge = .false.
/
EOF

echo "==> Writing nudge namelist (nudging ON)"
cat > "$CASE_NUDGE/run/ocn_curr_nudge_in" <<EOF
&ocn_curr_nudge_nml
  lcurr_nudge      = .true.
  curr_nudge_file  = '$CLIM_FILE'
  tau_nudge_days   = $TAU_DAYS
  nudge_lon_w      = $LON_W
  nudge_lon_e      = $LON_E
  nudge_lat_s      = $LAT_S
  nudge_lat_n      = $LAT_N
  nudge_buffer_deg = $BUFFER_DEG
/
EOF

# --- 3. configure both cases for 3-month cold start ---
for CASE in "$CASE_CTRL" "$CASE_NUDGE"; do
    echo "==> Configuring $CASE for 3-month cold start"
    (cd "$CASE" && \
        ./xmlchange -file env_run.xml -id STOP_N        -val 3 && \
        ./xmlchange -file env_run.xml -id STOP_OPTION   -val nmonths && \
        ./xmlchange -file env_run.xml -id REST_N        -val 1 && \
        ./xmlchange -file env_run.xml -id REST_OPTION   -val nmonths && \
        ./xmlchange -file env_run.xml -id CONTINUE_RUN  -val FALSE)
done

# --- 4. launch runs sequentially ---
CASENAME_CTRL=$(basename "$CASE_CTRL")
CASENAME_NUDGE=$(basename "$CASE_NUDGE")

echo "==> Launching ctrl run"
(cd "$CASE_CTRL"  && "./$CASENAME_CTRL.run")
echo "==> Launching nudge run"
(cd "$CASE_NUDGE" && "./$CASENAME_NUDGE.run")

# --- 5. verify ---
ARCHIVE_ROOT=$(cd "$CASE_CTRL" && ./xmlquery DOUT_S_ROOT | awk -F'= *' '{print $2}')
ARCHIVE_ROOT=${ARCHIVE_ROOT%/*}  # strip trailing case name if present

echo "==> Running verification"
python "$SCRIPT_DIR/verify_nudging.py" \
    --ctrl  "$ARCHIVE_ROOT/$CASENAME_CTRL/ocn/hist"  \
    --nudge "$ARCHIVE_ROOT/$CASENAME_NUDGE/ocn/hist" \
    --outdir "$OUTDIR" \
    --lon-w "$LON_W" --lon-e "$LON_E" --lat-s "$LAT_S" --lat-n "$LAT_N"

echo "==> Done. See $OUTDIR/nudge_verification.png and nudge_stats.txt"
