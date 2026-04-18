# Installation

## Prerequisites

* CESM 1.2.2 source tree (referred to as `$CESM_ROOT`)
* A created CESM case using a B compset on `gx1v6` (referred to as
  `$CASE_ROOT`). Other grids are supported in principle (see "Other grids"
  below) but untested.
* A Fortran compiler and netCDF (the same used to build CESM).
* Python 3.8+ with the packages in `requirements.txt`, for the utility
  scripts and verification.

## Automated install

From the repository root:

    CESM_ROOT=/path/to/cesm1_2_2 \
    CASE_ROOT=/path/to/your_case \
    bash scripts/install.sh

This copies the reference `baroclinic.F90` from your CESM tree into
`$CASE_ROOT/SourceMods/src.pop2/`, applies `patches/baroclinic.F90.patch`
to that copy, drops `src/forcing_ocncurr.F90` alongside it, and installs
an example namelist into `$CASE_ROOT/run/ocn_curr_nudge_in`.

CESM 1.2.2 picks up anything under `$CASE_ROOT/SourceMods/src.pop2/` at
build time, so no edits are needed inside `$CESM_ROOT`.

## Manual install

If the patch does not apply cleanly (e.g. you have other SourceMods
touching `baroclinic.F90`), copy both files manually and merge the three
hunks from `patches/baroclinic.F90.patch`:

* Add `use forcing_ocncurr, only: lcurr_nudge, ocncurr_nudge_init, ocncurr_nudge_uv`
  near the other forcing `use` statements (module header).
* Add `call ocncurr_nudge_init()` at the end of `init_baroclinic`,
  just before the closing `call flushm (stdout)`.
* Add `if (lcurr_nudge) call ocncurr_nudge_uv(iblock)` inside the second
  `do iblock = 1, nblocks_clinic` loop, immediately after the depth-mean
  removal (before the "note: at this point UVEL(newtime) and VVEL(newtime)"
  comment block).

Then copy `src/forcing_ocncurr.F90` into `$CASE_ROOT/SourceMods/src.pop2/`.

## Build and run

Rebuild the case (`$CASE_ROOT/*.build`) and submit as usual. On first
init, the ocean log should print:

    === Ocean current nudging ENABLED ===
        file       : /path/to/your/climatology.nc
        tau (days) :    30.0000000000000
       lon/lat    :   100.00  160.00  -20.00   15.00
        buffer deg :    5.00000000000000
    forcing_ocncurr: initialization complete

If you instead see `ocn_curr_nudge_in not found; nudging disabled`, place
a namelist at `$CASE_ROOT/run/ocn_curr_nudge_in` and restart.

## Preparing the climatology netCDF

The netCDF must contain two 2D float variables on the POP **U-grid**:

    UVEL_clim(nlat, nlon)   ! cm/s
    VVEL_clim(nlat, nlon)   ! cm/s

with dimensions exactly matching your POP grid (`(384, 320)` for gx1v6).
Two generator scripts are provided:

    # all zeros (sponge-like damping toward rest)
    python scripts/make_zero_clim.py --outfile /path/to/zero.nc

    # spatially uniform (simple sensitivity target)
    python scripts/make_uniform_clim.py --u 20 --v 0 \
        --outfile /path/to/uniform_u20.nc

For a real experiment you will likely want monthly-mean PHC, ECCO or a
model reanalysis regridded to your POP grid.

## Namelist reference

| name              | type   | default | meaning                                                    |
|-------------------|--------|---------|------------------------------------------------------------|
| `lcurr_nudge`     | logical| .false. | master on/off switch                                       |
| `curr_nudge_file` | string | ''      | absolute path to the climatology netCDF                    |
| `tau_nudge_days`  | real   | 30.0    | relaxation timescale (days); smaller is stronger           |
| `nudge_lon_w`     | real   | 100.0   | western edge of target region (deg E, in [0, 360))         |
| `nudge_lon_e`     | real   | 160.0   | eastern edge of target region (deg E)                      |
| `nudge_lat_s`     | real   | -20.0   | southern edge (deg N, in [-90, 90])                        |
| `nudge_lat_n`     | real   | 15.0    | northern edge (deg N)                                      |
| `nudge_buffer_deg`| real   | 5.0     | cosine-smoothed buffer width at each edge (degrees)        |

Namelist file location: `$CASE_ROOT/run/ocn_curr_nudge_in`. The file is
read directly by `forcing_ocncurr.F90`, not through CESM's build-namelist
machinery, so no entries are needed in `user_nl_pop2`.

## Other grids

The module reads the climatology assuming a 2D `(nlat, nlon)` file whose
dimensions match the POP grid at run time. To use a grid other than
gx1v6:

1. Generate a climatology at the right dimensions (pass `--nlon` /
   `--nlat` to the maker scripts, or regrid your own data).
2. No code change needed; the module loops over `nx_block, ny_block`
   and uses POP's `ULAT` / `ULON` from the grid module.

The mapping from the climatology's global `(i, j)` index to the local
block's global index is done via `this_block%i_glob` / `j_glob`, which
works for any POP-supported grid.
