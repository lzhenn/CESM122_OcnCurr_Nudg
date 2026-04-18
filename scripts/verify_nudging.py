#!/usr/bin/env python3
"""
verify_nudging.py

Compare monthly pop.h.YYYY-MM.nc history output between a control run and a
nudging run. Reports the time-mean UVEL/VVEL difference inside the nudging
target region and produces a 3-panel map (ctrl, nudge, nudge-ctrl) at the
surface.

If the module is working correctly, UVEL_nudge - UVEL_ctrl inside the box
should be shifted toward the prescribed climatology target. The magnitude
depends on the ratio of the nudging timescale to the ocean's natural
adjustment timescale (tau_natural is a few days for tropical surface
currents, so a 30-day nudging produces a modest but detectable shift).

Example:
    python verify_nudging.py \\
        --ctrl  /path/to/archive/my_ctrl/ocn/hist  \\
        --nudge /path/to/archive/my_nudge/ocn/hist \\
        --outdir ./output \\
        --lon-w 100 --lon-e 160 --lat-s -20 --lat-n 15
"""
import argparse
import glob
import os
import re
import sys

import numpy as np
import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import xarray as xr


def parse_args():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--ctrl",   required=True, help="control-run history dir (with pop.h.YYYY-MM.nc)")
    p.add_argument("--nudge",  required=True, help="nudging-run history dir (with pop.h.YYYY-MM.nc)")
    p.add_argument("--outdir", default="./output", help="directory for output figure + stats (default ./output)")
    p.add_argument("--lon-w", type=float, default=100.0, help="target region west edge (deg E)")
    p.add_argument("--lon-e", type=float, default=160.0, help="target region east edge (deg E)")
    p.add_argument("--lat-s", type=float, default=-20.0, help="target region south edge (deg N)")
    p.add_argument("--lat-n", type=float, default=15.0,  help="target region north edge (deg N)")
    return p.parse_args()


def load_monthly(histdir):
    flist = sorted(
        f for f in glob.glob(os.path.join(histdir, "*.pop.h.*.nc"))
        if re.search(r"\.pop\.h\.\d{4}-\d{2}\.nc$", f)
    )
    if not flist:
        sys.exit(f"ERROR: no monthly pop.h.YYYY-MM.nc files in {histdir}")
    print(f"  Loading {len(flist)} monthly files from {histdir}")
    keep = ["UVEL", "VVEL", "ULONG", "ULAT", "z_t"]
    arrs = []
    for f in flist:
        d = xr.open_dataset(f, decode_times=False)
        present = [v for v in keep if v in d.variables]
        arrs.append(d[present])
    ds = xr.concat(arrs, dim="time", data_vars="minimal", coords="minimal", compat="override")
    return ds.mean(dim="time")


def rmean(arr, mask):
    vals = arr.values[mask]
    vals = vals[np.isfinite(vals)]
    return float(np.mean(vals)) if vals.size else float("nan")


def slice_region(arr, lat2d, lon2d, lon_w, lon_e, lat_s, lat_n, pad=5.0):
    mask = (
        (lon2d >= lon_w - pad) & (lon2d <= lon_e + pad) &
        (lat2d >= lat_s - pad) & (lat2d <= lat_n + pad)
    )
    rows = np.where(mask.any(axis=1))[0]
    cols = np.where(mask.any(axis=0))[0]
    r0, r1 = rows[0], rows[-1] + 1
    c0, c1 = cols[0], cols[-1] + 1
    return arr.values[r0:r1, c0:c1], lat2d[r0:r1, c0:c1], lon2d[r0:r1, c0:c1]


def main():
    args = parse_args()
    os.makedirs(args.outdir, exist_ok=True)

    print("Loading ctrl  ...")
    ctrl = load_monthly(args.ctrl)
    print("Loading nudge ...")
    nudge = load_monthly(args.nudge)

    ctrl_u  = ctrl["UVEL"].isel(z_t=0)
    nudge_u = nudge["UVEL"].isel(z_t=0)
    diff_u  = nudge_u - ctrl_u
    ctrl_v  = ctrl["VVEL"].isel(z_t=0)
    nudge_v = nudge["VVEL"].isel(z_t=0)
    diff_v  = nudge_v - ctrl_v

    lat2d = ctrl["ULAT"].values
    lon2d = ctrl["ULONG"].values
    tgt = (
        (lon2d >= args.lon_w) & (lon2d <= args.lon_e) &
        (lat2d >= args.lat_s) & (lat2d <= args.lat_n)
    )

    stats = [
        f"=== Nudging verification: surface mean in target box "
        f"({args.lon_w:.0f}-{args.lon_e:.0f} E, {args.lat_s:.0f}-{args.lat_n:.0f} N) ===",
        f"  ctrl  UVEL : {rmean(ctrl_u,  tgt):+8.3f} cm/s",
        f"  nudge UVEL : {rmean(nudge_u, tgt):+8.3f} cm/s",
        f"  diff  UVEL : {rmean(diff_u,  tgt):+8.3f} cm/s  (nudge-ctrl)",
        f"  ctrl  VVEL : {rmean(ctrl_v,  tgt):+8.3f} cm/s",
        f"  nudge VVEL : {rmean(nudge_v, tgt):+8.3f} cm/s",
        f"  diff  VVEL : {rmean(diff_v,  tgt):+8.3f} cm/s  (nudge-ctrl)",
    ]
    print("\n".join(stats))
    with open(os.path.join(args.outdir, "nudge_stats.txt"), "w") as fh:
        fh.write("\n".join(stats) + "\n")

    cu, lats, lons = slice_region(ctrl_u,  lat2d, lon2d, args.lon_w, args.lon_e, args.lat_s, args.lat_n)
    nu, _, _       = slice_region(nudge_u, lat2d, lon2d, args.lon_w, args.lon_e, args.lat_s, args.lat_n)
    du, _, _       = slice_region(diff_u,  lat2d, lon2d, args.lon_w, args.lon_e, args.lat_s, args.lat_n)

    clim = max(abs(np.nanpercentile(cu, 98)), abs(np.nanpercentile(nu, 98)), 5.0)
    dclim = max(abs(np.nanpercentile(du, 2)), abs(np.nanpercentile(du, 98)), 1.0)

    fig, axes = plt.subplots(1, 3, figsize=(16, 5))
    panels = [
        (cu, "ctrl UVEL (cm/s)",       clim),
        (nu, "nudge UVEL (cm/s)",      clim),
        (du, "nudge-ctrl UVEL (cm/s)", dclim),
    ]
    for ax, (data, title, vmax) in zip(axes, panels):
        im = ax.pcolormesh(lons, lats, data, cmap="RdBu_r", vmin=-vmax, vmax=vmax, shading="auto")
        plt.colorbar(im, ax=ax, orientation="horizontal", pad=0.08, fraction=0.05)
        ax.plot(
            [args.lon_w, args.lon_e, args.lon_e, args.lon_w, args.lon_w],
            [args.lat_s, args.lat_s, args.lat_n, args.lat_n, args.lat_s],
            "k--", linewidth=1.2, label="target region",
        )
        ax.set_title(title)
        ax.set_xlabel("Longitude (deg E)")
        ax.set_ylabel("Latitude (deg N)")
    axes[0].legend(fontsize=8)
    fig.suptitle("Surface UVEL: time-mean, ctrl vs nudge")
    plt.tight_layout()
    outpng = os.path.join(args.outdir, "nudge_verification.png")
    plt.savefig(outpng, dpi=150, bbox_inches="tight")
    print(f"\nSaved: {outpng}")
    print(f"Saved: {os.path.join(args.outdir, 'nudge_stats.txt')}")


if __name__ == "__main__":
    main()
