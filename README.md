# SuperNOVAS.jl

[![Build Status](https://github.com/mkretlow/SuperNOVAS.jl/workflows/CI/badge.svg)](https://github.com/mkretlow/SuperNOVAS.jl/actions)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

A Julia wrapper for the [SuperNOVAS](https://github.com/Smithsonian/SuperNOVAS) C library - a high-precision astrometry library for calculating positions of celestial objects.

## Overview

SuperNOVAS is a fork of the Naval Observatory Vector Astrometry Software (NOVAS) C library, providing:

- High-precision astrometry calculations (microarcsecond level)
- Support for IAU 2000/2006 standards
- Fast position calculations (orders of magnitude faster than astropy)
- Thread-safe calculations
- Solar system ephemeris integration (via CALCEPH or CSPICE)

This Julia wrapper provides a convenient interface to SuperNOVAS functionality while maintaining high performance.

## Prerequisites
For full precision you need to have installed either CALCEPH or CSPICE on your system.

**CALCEPH:**
Install a binary package as decribed on [CALCEPH website](https://calceph.imcce.fr/packages/index.html).

**CSPICE:** TBD
### Installing SuperNOVAS C Library

You need to have the SuperNOVAS C library installed on your system. Choose one of the following methods:

#### Option 1: Package Manager (Recommended)

**On Debian/Ubuntu:**
```bash
sudo apt-get install libsupernovas1 libsupernovas-dev
```

**On Fedora/RHEL/CentOS:**
```bash
sudo dnf install supernovas supernovas-devel
```

**On macOS (Homebrew):**
```bash
brew tap attipaci/pub
brew install supernovas
```

#### Option 2: Build from Source

```bash
git clone https://github.com/Smithsonian/SuperNOVAS.git
cd SuperNOVAS
make
sudo make install
```

Or using CMake:

```bash
git clone https://github.com/Smithsonian/SuperNOVAS.git
cd SuperNOVAS
cmake -B build -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=ON -DENABLE_CALCEPH=ON
cmake --build build
sudo cmake --install build --prefix /usr/local
```

## Installation

Once the SuperNOVAS C library is installed:

```julia
using Pkg
Pkg.add(url="https://github.com/mkretlow/SuperNOVAS.jl")
```

Or for development:

```julia
using Pkg
Pkg.develop(path="/path/to/SuperNOVAS.jl")
```

## Important Note on Ephemeris

**Most star position calculation functions in SuperNOVAS require an ephemeris provider** to obtain Earth's position for proper aberration corrections. Without an ephemeris provider configured:

- ✅ Date/time utilities work (e.g., `julian_date`, `cal_date`)
- ✅ Object and observer creation works
- ✅ Coordinate transformation functions work
- ❌ Star position calculations fail (e.g., `app_star`, `virtual_star`, `topo_star`)
- ❌ Planet position calculations fail

### Quick Fix: Build SuperNOVAS with Default Ephemeris

If you built SuperNOVAS from source, make sure it includes the default `solsys3` module:

```bash
cd SuperNOVAS
make clean
make shared  # Should include solsys3 by default
sudo make install
```

### Full Solution: Configure CALCEPH or CSPICE

For production use and full accuracy, configure an ephemeris provider:

- **CALCEPH** (recommended): See [CALCEPH integration](#using-calceph) section
- **CSPICE**: See [CSPICE integration](#using-cspice) section

The wrapper will be extended to support these in future versions.

### Basic Star Position Calculation

```julia
using SuperNOVAS

# Create a catalog entry for Sirius
star = make_cat_entry(
    "Sirius",           # Name
    "HIP",              # Catalog
    32349,              # Star number
    6.7524722,          # RA in hours
    -16.716111,         # Dec in degrees
    -546.01 / 3600.0,   # Proper motion in RA
    -1223.08 / 3600.0,  # Proper motion in Dec
    379.21,             # Parallax in mas
    -5.5                # Radial velocity in km/s
)

# Calculate Julian Date
jd_tt = julian_date(2024, 1, 1, 0.0)

# Get apparent position - use REDUCED_ACCURACY without ephemeris
result = app_star(jd_tt, star, NOVAS_REDUCED_ACCURACY)
println("RA: $(result.ra) hours, Dec: $(result.dec) degrees")
```

**Note:** `NOVAS_FULL_ACCURACY` requires an ephemeris provider (CALCEPH or CSPICE) for gravitational deflection calculations. Without it, use `NOVAS_REDUCED_ACCURACY` which provides ~1 milliarcsecond precision.

### Topocentric Observations

```julia
# Create observer at a specific location
observer = make_observer_on_surface(
    51.4769,    # Latitude (degrees)
    -0.0005,    # Longitude (degrees, West negative)
    46.0,       # Height (meters)
    15.0,       # Temperature (Celsius)
    1013.25     # Pressure (millibars)
)

# Calculate topocentric position
jd_tt = julian_date(2024, 6, 15, 20.0)
ut1_to_tt = 69.0  # UT1-TT difference in seconds

result = topo_star(jd_tt, ut1_to_tt, star, observer, NOVAS_FULL_ACCURACY)
```

### Coordinate Transformations

```julia
# Convert equatorial to horizontal coordinates
location = OnSurface()
location.latitude = 19.8207
location.longitude = -155.4681
location.height = 4205.0

result = equ2hor(jd_ut1, ut1_to_tt, NOVAS_FULL_ACCURACY,
                 x_pole, y_pole, location, ra, dec, 1)
                 
altitude = 90.0 - result.zenith_distance
println("Azimuth: $(result.azimuth)°, Altitude: $altitude°")
```

## Features

### Currently Implemented

- ✅ Basic catalog star positions
- ✅ Apparent and topocentric positions
- ✅ Coordinate transformations (equatorial ↔ horizontal)
- ✅ Date/time utilities (Julian Date conversions)
- ✅ Observer location definitions
- ✅ Planet object creation (requires ephemeris provider)
- ✅ Accuracy modes (reduced/full)

### Planned Features

- ⏳ Complete frame-based API (`novas_frame`)
- ⏳ Time specification API (`novas_timespec`)
- ⏳ Advanced coordinate systems (MOD, CIRS, TIRS, ITRS)
- ⏳ Refraction models
- ⏳ Gravitational deflection
- ⏳ Ephemeris provider integration (CALCEPH, CSPICE)
- ⏳ Orbital elements support
- ⏳ String parsing utilities

## Examples

See the `examples/` directory for more detailed usage examples:

- `basic_usage.jl` - Comprehensive examples of various calculations
- Additional examples to be added

Run examples:
```julia
include("examples/basic_usage.jl")
run_all_examples()
```

## Accuracy

SuperNOVAS supports two accuracy modes:

- `NOVAS_REDUCED_ACCURACY` - ~1 milliarcsecond precision
- `NOVAS_FULL_ACCURACY` - ~1 microarcsecond precision*

*Full accuracy requires a high-precision ephemeris provider (CALCEPH or CSPICE) for Solar system bodies and gravitational deflection calculations.

## Solar System Ephemerides

For calculating positions of planets and other Solar system bodies, you need to integrate an ephemeris provider:

### Using CALCEPH

```bash
# Build SuperNOVAS with CALCEPH support
make CALCEPH_SUPPORT=1
```

Then in Julia (binding to be implemented):
```julia
# Load ephemeris file
eph = calceph_open("de440.bsp")
novas_use_calceph(eph)
```

### Using CSPICE

```bash
# Build SuperNOVAS with CSPICE support  
make CSPICE_SUPPORT=1
```

See [SuperNOVAS documentation](https://smithsonian.github.io/SuperNOVAS/) for more details.

## Performance

SuperNOVAS is extremely fast, providing:

- 3-5 orders of magnitude faster than astropy in single-threaded mode
- Thread-safe calculations for parallel processing
- Efficient frame-based calculations for multiple objects

## Documentation

- [SuperNOVAS Official Documentation](https://smithsonian.github.io/SuperNOVAS/doc/html/files.html)
- [NOVAS Concepts Guide](https://aa.usno.navy.mil/software/novas_info)
- [API Reference](docs/api.md) (to be added)

## Contributing

Contributions are welcome! Please:

1. Fork the repository
2. Create a feature branch
3. Add tests for new functionality
4. Submit a pull request

## License

This wrapper is released under the same license as SuperNOVAS (Unlicense).

SuperNOVAS itself is in the public domain and can be used without restrictions.

## Acknowledgments

- SuperNOVAS by Attila Kovács at the Center for Astrophysics | Harvard & Smithsonian
- Original NOVAS C library by the U.S. Naval Observatory
- Julia community for excellent C interop support

## References

- SuperNOVAS GitHub: https://github.com/Smithsonian/SuperNOVAS
- NOVAS Home: https://aa.usno.navy.mil/software/novas_info
- IAU Standards: https://www.iau.org/science/scientific_bodies/commissions/

## Support

For issues with:
- This Julia wrapper: Open an issue on GitHub
- SuperNOVAS library itself: See [SuperNOVAS issues](https://github.com/Smithsonian/SuperNOVAS/issues)
- General astrometry questions: Consult the NOVAS documentation