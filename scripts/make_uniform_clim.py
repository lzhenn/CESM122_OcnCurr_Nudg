#!/usr/bin/env python3
"""
make_uniform_clim.py

Generate a spatially uniform U/V climatology netCDF for POP2 nudging.

Useful as a simple sensitivity target: drive the region toward a constant
current of magnitude (U, V) cm/s. Spatial masking (region + buffer) is
handled inside forcing_ocncurr.F90, so the uniform field only matters
within the box set by the namelist.

Example (eastward 20 cm/s target):
    python make_uniform_clim.py --u 20 --v 0 --outfile ./ocn_curr_nudge_u20.nc
"""
import argparse
import os

import numpy as np
import netCDF4 as nc


def parse_args():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--outfile", required=True, help="output netCDF path")
    p.add_argument("--u", type=float, required=True, help="uniform U velocity (cm/s, positive = eastward)")
    p.add_argument("--v", type=float, required=True, help="uniform V velocity (cm/s, positive = northward)")
    p.add_argument("--nlon", type=int, default=320, help="number of longitude points (default 320 for gx1v6)")
    p.add_argument("--nlat", type=int, default=384, help="number of latitude points (default 384 for gx1v6)")
    return p.parse_args()


def main():
    args = parse_args()
    outdir = os.path.dirname(os.path.abspath(args.outfile))
    os.makedirs(outdir, exist_ok=True)

    with nc.Dataset(args.outfile, "w", format="NETCDF3_CLASSIC") as ds:
        ds.title = f"Uniform (U={args.u}, V={args.v}) cm/s climatology for POP2 nudging"
        ds.source = "make_uniform_clim.py"
        ds.grid = f"({args.nlat}, {args.nlon})"
        ds.note = (
            f"UVEL_clim = {args.u} cm/s, VVEL_clim = {args.v} cm/s (spatially uniform). "
            "The effective nudging region is set in the ocn_curr_nudge_nml namelist."
        )

        ds.createDimension("nlon", args.nlon)
        ds.createDimension("nlat", args.nlat)

        u = ds.createVariable("UVEL_clim", "f4", ("nlat", "nlon"))
        u.long_name = "U velocity climatology (nudging target)"
        u.units = "cm/s"
        u[:] = np.full((args.nlat, args.nlon), args.u, dtype=np.float32)

        v = ds.createVariable("VVEL_clim", "f4", ("nlat", "nlon"))
        v.long_name = "V velocity climatology (nudging target)"
        v.units = "cm/s"
        v[:] = np.full((args.nlat, args.nlon), args.v, dtype=np.float32)

    print(f"Written: {args.outfile}")
    print(f"  shape = ({args.nlat}, {args.nlon})")
    print(f"  UVEL_clim = {args.u} cm/s (uniform)")
    print(f"  VVEL_clim = {args.v} cm/s (uniform)")


if __name__ == "__main__":
    main()
