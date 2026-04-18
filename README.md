# CESM122_OcnCurr_Nudg

Ocean current nudging module for POP2 in CESM 1.2.2.

This package relaxes the horizontal ocean velocities (U, V) toward a
prescribed 2D climatology inside a user-defined rectangular lat/lon region,
with cosine-smoothed edge buffers. It ships as a drop-in POP2 SourceMod:
no edits to the CESM source tree are required.

Use cases:

* Sensitivity experiments that need the atmosphere to see a prescribed
  surface-current distribution (e.g. held-fixed WBCs, idealized jets).
* Mechanism tests where a region is damped toward rest.
* Hybrid coupled-uncoupled configurations where part of the ocean is
  driven externally.

## Features

* Nudges `UVEL` and `VVEL` at every vertical level; `WVEL` is left to be
  diagnosed from continuity.
* Depth-uniform 2D target (`UVEL_clim(nlat, nlon)`, `VVEL_clim(nlat, nlon)`).
* Rectangular target region with independent cosine buffers on each of
  the four edges.
* Namelist-driven: region, timescale, buffer width, master on/off switch.
* Single-file dependency on POP2 internals (uses only public symbols).
* Tested on POP gx1v6 (320x384) with a B_1850_CAM5_CN compset.

## Limitations

* Target climatology is 2D (depth-uniform). 3D targets are not supported
  in this release.
* Tested only on gx1v6. Other POP grids should work if the climatology
  dimensions match (see `docs/INSTALL.md`), but have not been verified.
* `tau_nudge_days` must comfortably exceed the baroclinic time step
  (tens of minutes on gx1v6); the default 30-day timescale is deep in
  the weak-relaxation regime.
* In regions where wind stress drives a fast (~days) current adjustment,
  a 30-day timescale produces only a modest pull toward the target. See
  `docs/VALIDATION.md` for a quantitative example.

## Quick start

```bash
# 1. Install into an existing CESM 1.2.2 case
CESM_ROOT=/path/to/cesm1_2_2 \
CASE_ROOT=/path/to/your_case \
bash scripts/install.sh

# 2. Generate a test climatology (uniform 20 cm/s eastward)
python scripts/make_uniform_clim.py \
    --u 20 --v 0 \
    --outfile /path/to/inputdata/ocn_curr_nudge_u20.nc

# 3. Point the namelist at it
$EDITOR $CASE_ROOT/run/ocn_curr_nudge_in
#   -> set curr_nudge_file = '/path/to/inputdata/ocn_curr_nudge_u20.nc'
#   -> set lcurr_nudge = .true.

# 4. Rebuild and run the case
( cd $CASE_ROOT && ./*.build && ./*.run )
```

Confirm the module initialized by grep'ing the ocean log for
`Ocean current nudging ENABLED`.

## Documentation

| file                                             | content                                                      |
|--------------------------------------------------|--------------------------------------------------------------|
| [`docs/INSTALL.md`](docs/INSTALL.md)             | prerequisites, install steps, namelist reference, grid notes |
| [`docs/ALGORITHM.md`](docs/ALGORITHM.md)         | relaxation equation, mask definition, stability notes        |
| [`docs/VALIDATION.md`](docs/VALIDATION.md)       | 3-month ctrl vs nudge result on gx1v6                        |
| [`examples/ocn_curr_nudge_in`](examples/ocn_curr_nudge_in) | annotated example namelist                        |

## Repository layout

```
CESM122_OcnCurr_Nudg/
├── src/forcing_ocncurr.F90         POP2 module (drop into SourceMods/src.pop2/)
├── patches/baroclinic.F90.patch    three hunks added to baroclinic.F90
├── scripts/
│   ├── install.sh                  automated install into a case
│   ├── make_zero_clim.py           generate an all-zero climatology
│   ├── make_uniform_clim.py        generate a spatially uniform climatology
│   ├── verify_nudging.py           compare ctrl vs nudge monthly output
│   └── run_example.sh              end-to-end reproduction of docs/VALIDATION.md
├── examples/ocn_curr_nudge_in      annotated namelist template
├── docs/                           INSTALL, ALGORITHM, VALIDATION
├── figures/nudge_verification.png  validation result
├── requirements.txt                Python deps for the utility scripts
└── LICENSE                         MIT
```

## License

MIT. See [`LICENSE`](LICENSE).

The patch in `patches/baroclinic.F90.patch` describes changes to a file
distributed as part of CESM 1.2.2. The original `baroclinic.F90` is not
redistributed here; the patch is applied on the user's local CESM tree
via `scripts/install.sh`.
