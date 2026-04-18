# Validation

## Setup

* **Compset / grid**: B_1850_CAM5_CN on f09_g16 (POP gx1v6)
* **Integration**: cold start, 3 months (model year 0001-01 through 0001-03)
* **Nudging**: `lcurr_nudge = .true.`, `tau_nudge_days = 30`, target region
  `(100-160 E, 20 S-15 N)`, 5 deg cosine buffer, `UVEL_clim = 20 cm/s`
  and `VVEL_clim = 0 cm/s` (uniform inside the target box).
* **Control**: identical compset, grid, compile options and cold start;
  `lcurr_nudge = .false.`.

Both cases were run on the same host with identical binaries (the nudging
code compiles in but is bypassed at runtime when `lcurr_nudge = .false.`).

## Log check

The ocean log of the nudging run prints:

    === Ocean current nudging ENABLED ===
        file       : .../ocn_curr_nudge_u20.nc
        tau (days) :    30.0000000000000
       lon/lat    :   100.00  160.00  -20.00   15.00
        buffer deg :    5.00000000000000
    forcing_ocncurr: initialization complete

confirming that the namelist is read and the mask initialized.

## Regional-mean surface velocity

3-month time mean inside the target box (no area weighting; simple
grid-point mean):

|                       | ctrl    | nudge   | diff (nudge - ctrl) |
|-----------------------|---------|---------|---------------------|
| UVEL surface (cm/s)   | -3.45   | -2.37   | **+1.08**           |
| VVEL surface (cm/s)   | +1.51   | +1.63   | +0.12               |

Interpretation:

* UVEL shifts toward the `+20 cm/s` target: the difference is **positive
  and inside the target box**, as expected.
* VVEL is effectively unchanged: `V_clim = 0`, so nudging does not
  generate a meridional signal of its own.
* The `+1.08 cm/s` magnitude is much smaller than the `+20 cm/s` target.
  This is the expected signature of weak nudging: when the ocean's
  natural adjustment timescale (a few days under wind stress) is shorter
  than `tau_nudge_days = 30`, the nudging only provides a modest pull
  toward the target. To get closer to the target, decrease `tau` to a
  few days.

## Spatial pattern

![ctrl / nudge / diff UVEL](../figures/nudge_verification.png)

Three-panel map of surface UVEL time-mean (ctrl, nudge, nudge-ctrl)
over the region `(95-165 E, 25 S-20 N)`:

* The difference panel is near-zero (white) outside the target box
  (dashed line), confirming that the mask localizes the forcing.
* Inside the box the difference is smooth and biased positive, with no
  sharp discontinuities at the box edges: the cosine buffer works.
* The sign and spatial structure of the difference are consistent with
  the module doing what it claims.

## Reproducing this test

Given two otherwise identical built cases `CASE_CTRL` and `CASE_NUDGE`:

    CASE_CTRL=/path/to/ctrl_case \
    CASE_NUDGE=/path/to/nudge_case \
    CLIM_FILE=/path/to/inputdata/ocn_curr_nudge_u20.nc \
    bash scripts/run_example.sh

This regenerates the climatology, writes namelists for both cases, runs
them back-to-back for 3 months, and regenerates the figure above.
