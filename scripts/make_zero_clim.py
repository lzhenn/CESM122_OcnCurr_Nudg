#!/usr/bin/env python3
"""
make_zero_clim.py

Generate an all-zero U/V climatology netCDF for POP2 nudging.

Useful as a "damping target": nudging the target region toward zero makes the
box behave like a sponge. Also handy for mechanism testing (nudging on a cold
start from rest should show negligible change; non-zero UVEL/VVEL anomalies
that appear are from coupled dynamics, not initialization).

Dimensions are set for POP gx1v6 (nlon=320, nlat=384) by default; pass
--nlon/--nlat for other grids.

Example:
    python make_zero_clim.py --outfile ./ocn_curr_nudge_zero.nc
"""
import argparse
import os

import numpy as np
import netCDF4 as nc


def parse_args():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--outfile", required=True, help="output netCDF path")
    p.add_argument("--nlon", type=int, default=320, help="number of longitude points (default 320 for gx1v6)")
    p.add_argument("--nlat", type=int, default=384, help="number of latitude points (default 384 for gx1v6)")
    return p.parse_args()


def main():
    args = parse_args()
    outdir = os.path.dirname(os.path.abspath(args.outfile))
    os.makedirs(outdir, exist_ok=True)

    with nc.Dataset(args.outfile, "w", format="NETCDF3_CLASSIC") as ds:
        ds.title = "All-zero U/V climatology for POP2 ocean-current nudging"
        ds.source = "make_zero_clim.py"
        ds.grid = f"({args.nlat}, {args.nlon})"
        ds.note = "UVEL_clim and VVEL_clim are identically zero."

        ds.createDimension("nlon", args.nlon)
        ds.createDimension("nlat", args.nlat)

        u = ds.createVariable("UVEL_clim", "f4", ("nlat", "nlon"))
        u.long_name = "U velocity climatology (nudging target)"
        u.units = "cm/s"
        u[:] = np.zeros((args.nlat, args.nlon), dtype=np.float32)

        v = ds.createVariable("VVEL_clim", "f4", ("nlat", "nlon"))
        v.long_name = "V velocity climatology (nudging target)"
        v.units = "cm/s"
        v[:] = np.zeros((args.nlat, args.nlon), dtype=np.float32)

    print(f"Written: {args.outfile}")
    print(f"  shape = ({args.nlat}, {args.nlon}), all zero")


if __name__ == "__main__":
    main()
