# Algorithm

## Governing equation

At each POP2 baroclinic time step, the module applies a Newtonian relaxation
to the horizontal velocity components inside a user-defined target region:

    U_new(i,j,k) = U_new(i,j,k) - (c2dtu * mask(i,j) / tau) * (U_new(i,j,k) - U_clim(i,j))
    V_new(i,j,k) = V_new(i,j,k) - (c2dtu * mask(i,j) / tau) * (V_new(i,j,k) - V_clim(i,j))

where

| symbol       | meaning                                                  |
|--------------|----------------------------------------------------------|
| `c2dtu`      | baroclinic time-step factor (`2 * dt_baroclinic`, POP)   |
| `tau`        | nudging timescale in seconds (`tau_nudge_days * 86400`)  |
| `mask(i,j)`  | spatial weight in [0, 1] (region + buffer + land mask)   |
| `U_clim`     | prescribed target U velocity (2D, depth-uniform)         |
| `V_clim`     | prescribed target V velocity (2D, depth-uniform)         |

The same relaxation is applied at every vertical level from `k = 1` to
`KMU(i,j)`, so the target is **depth-uniform** with the current release.

## Spatial mask

The mask is the product of independent cosine tapers in latitude and
longitude, multiplied by a land mask (`KMU == 0` -> `mask = 0`):

    mask(i,j) = w_lon(i,j) * w_lat(i,j) * (KMU > 0)

For each direction `x` with region `[x_s, x_n]` and buffer width `b`:

    w(x) = 0                                             for x < x_s        or x > x_n
         = 0.5 * (1 - cos(pi * (x - x_s) / b))           for x_s <= x <= x_s + b
         = 1                                             for x_s + b <= x <= x_n - b
         = 0.5 * (1 - cos(pi * (x_n - x) / b))           for x_n - b <= x <= x_n
         = 0                                             elsewhere

This gives `mask == 0` outside the box, `mask == 1` in the core, and a
smooth cosine ramp across the buffer zone on all four edges.

## Insertion point

The relaxation is applied **after the depth-mean removal** inside POP2's
second block loop (in `baroclinic_driver`). At that point `UVEL(newtime)`
and `VVEL(newtime)` hold the baroclinic (depth-mean-removed) velocity; the
barotropic correction is added later in `step()`. Relaxing here means the
nudging acts on the baroclinic velocity only, leaving the barotropic mode
to be computed from the adjusted baroclinic field.

## Stability

For the default `tau = 30 days` and a typical gx1v6 baroclinic step of
`~1800 s`, the per-step relaxation coefficient at full mask is

    fac = c2dtu / tau = 3600 / 2.592e6 ~ 1.4e-3

well within the weak-relaxation limit. Using `tau` substantially smaller
than the baroclinic step would produce instability; in practice any
`tau_nudge_days >= 1` is safe.

## What is NOT nudged

* `W` (vertical velocity) is diagnosed from continuity; the module does
  not force it directly.
* Temperature, salinity, and tracers are untouched.
* The barotropic velocity (solved later) is not directly relaxed; it
  inherits whatever adjustment the baroclinic relaxation propagates
  through the pressure/continuity solve.
