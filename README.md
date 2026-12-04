# SuperNOVAS.jl

Julia bindings for [SuperNOVAS](https://github.com/Smithsonian/SuperNOVAS), the C astrometry library. The wrapper is in early development and its API may change.

The package covers calendar and time-scale conversions, catalog stars and major planets, observing frames, and apparent and horizontal positions. The native ABI baseline is **SuperNOVAS 1.5.0**.

## Installation

Build the pinned native library from source or use a matching installation.

```sh
git clone --depth 1 --branch v1.5.0 https://github.com/Smithsonian/SuperNOVAS.git
cd SuperNOVAS
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=ON -DBUILD_TESTING=OFF
cmake --build build --config Release
cmake --install build --config Release --prefix "$PWD/install"
```

Install the CALCEPH development package and configure SuperNOVAS with `-DENABLE_CALCEPH=ON` to build its optional plugin. The plugin and core library should come from the same build.

Point Julia at the native library before importing the package. On Linux, set the path to the shared object.

```sh
export SUPERNOVAS_LIBRARY=/path/to/SuperNOVAS/install/lib/libsupernovas.so
```

The loader also searches normal system paths. If CALCEPH or its plugin are outside those paths, set `SUPERNOVAS_CALCEPH_LIBRARY` and `SUPERNOVAS_CALCEPH_PLUGIN` to their respective files. The operating system's loader must also be able to resolve the plugin's native dependencies.

```julia
using Pkg
Pkg.add(url="https://github.com/mkretlow/SuperNOVAS.jl")
```

## Apparent and observed star positions

```julia
using SuperNOVAS

sirius = make_cat_object(make_cat_entry(
    "Sirius", "HIP", 32349, 6.7524722, -16.716111,
    -546.01, -1223.08, 379.21, -5.5,
))
greenwich = make_observer_on_surface(51.4769, -0.0005, 46.0)

# 2000-01-01 12:00 UTC. TAI − UTC = 32 s; DUT1 = 0.1 s for this example.
time = novas_set_time(NOVAS_UTC, 2451545, 0.0, 32, 0.1)
frame = novas_make_frame(NOVAS_REDUCED_ACCURACY, greenwich, time)
apparent = novas_sky_pos(sirius, frame, NOVAS_CIRS)
observed = novas_app_to_hor(frame, NOVAS_CIRS, apparent.ra, apparent.dec)
```

Catalog entries use ICRS coordinates. `make_cat_object` assumes J2000 by default. For Gaia DR3 astrometry, pass `epoch=2016.0` to propagate the catalog entry to J2000. RA is in hours, Dec in degrees, proper motion in milliarcseconds per year, parallax in milliarcseconds, and radial velocity in km/s. The RA proper motion includes the cosine of declination.

The horizontal result gives azimuth from north through east and elevation above the horizon, both in degrees. The `:optical` refraction model uses the site's temperature (°C) and pressure (mbar). The `:radio` and `:wave` models also use relative humidity (%). The `:wave` model uses the native default wavelength of 0.55 μm and is intended for elevations above the horizon. Use measured DUT1 and polar motion for precision work. The frame's polar-motion arguments are in milliarcseconds.

Use `novas_make_transform(frame, NOVAS_CIRS, NOVAS_ITRS)` to rotate a vector or an apparent sky position between reference systems at the frame's time and location. Apply it with `novas_transform_vector` or `novas_transform_sky_pos`. The latter retains distance and radial velocity.

The built-in Earth/Sun provider supports reduced-accuracy stellar calculations. Use a frame with CALCEPH for full-accuracy or planetary calculations.

```julia
open_ephemeris("/path/to/de440s.bsp") do ephemeris
    frame = novas_make_frame(NOVAS_FULL_ACCURACY, greenwich, time; ephemeris)
    mars = novas_sky_pos(make_planet(NOVAS_MARS), frame, NOVAS_CIRS)
    novas_app_to_hor(frame, NOVAS_CIRS, mars.ra, mars.dec)
end
```

The ephemeris file must cover the observation time. Keep it open while computing positions with its frame. The do-block closes it on exit. Use `close(ephemeris)` when opening a file without a do-block.

## Examples and tests

Run `julia --project=. examples/basic_usage.jl` from the package directory. Pass a DE440 file covering J2000 as an argument to run the CALCEPH example too.

Run `julia --project=. test/runtests.jl` with the native library available. Set `SUPERNOVAS_TEST_EPHEMERIS` to the SuperNOVAS 1.5.0 `test/ephem/de440s-j2000.bsp` fixture to include the CALCEPH integration tests.

See the [SuperNOVAS C documentation](https://smithsonian.github.io/SuperNOVAS/) for the underlying algorithms and reference frames.

## License

This wrapper is released under the MIT license. SuperNOVAS is distributed under its [own license](https://github.com/Smithsonian/SuperNOVAS/blob/v1.5.0/LICENSE).
