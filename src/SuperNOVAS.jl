module SuperNOVAS

using Libdl

# Retain the handles for the lifetime of the Julia process.
const libsupernovas = Ref{String}()
const native_library = Ref{Ptr{Cvoid}}(C_NULL)
const provider_lock = ReentrantLock()

function __init__()
    override = get(ENV, "SUPERNOVAS_LIBRARY", "")
    candidates = isempty(override) ? [
        "libsupernovas", "supernovas",
        joinpath("/usr/local/lib", "libsupernovas"),
        joinpath("/usr/lib", "libsupernovas"),
        joinpath(homedir(), ".local", "lib", "libsupernovas"),
    ] : [override]
    for path in candidates
        handle = Libdl.dlopen_e(path)
        handle == C_NULL && continue
        native_library[] = handle
        libsupernovas[] = Libdl.dlpath(handle)
        return
    end
    error("Could not load SuperNOVAS. Set SUPERNOVAS_LIBRARY to the shared library path. Tried: " *
          join(candidates, ", "))
end

native_symbol(name::Symbol) = Libdl.dlsym(native_library[], name)

struct NovasError <: Exception
    operation::Symbol
    status::Int
end

Base.showerror(io::IO, err::NovasError) =
    print(io, err.operation, " failed (SuperNOVAS status ", err.status, ")")

function check_status(operation, status)
    iszero(status) || throw(NovasError(operation, status))
    return nothing
end

# Constants from novas.h
const NOVAS_JD_J2000 = 2451545.0
const NOVAS_AU = 1.495978707e11  # meters

# Enums
@enum NovasAccuracy::Int32 begin
    NOVAS_FULL_ACCURACY = 0
    NOVAS_REDUCED_ACCURACY = 1
end

@enum NovasEquator::Int32 begin
    NOVAS_MEAN_EQUATOR = 0
    NOVAS_TRUE_EQUATOR = 1
    NOVAS_GCRS_EQUATOR = 2
end

@enum NovasReferenceSystem::Int32 begin
    NOVAS_GCRS = 0
    NOVAS_TOD = 1
    NOVAS_CIRS = 2
    NOVAS_ICRS = 3
    NOVAS_J2000 = 4
    NOVAS_MOD = 5
    NOVAS_TIRS = 6
    NOVAS_ITRS = 7
end

@enum NovasPlanet::Int32 begin
    NOVAS_MERCURY = 1
    NOVAS_VENUS = 2
    NOVAS_EARTH = 3
    NOVAS_MARS = 4
    NOVAS_JUPITER = 5
    NOVAS_SATURN = 6
    NOVAS_URANUS = 7
    NOVAS_NEPTUNE = 8
    NOVAS_PLUTO = 9
    NOVAS_SUN = 10
    NOVAS_MOON = 11
    NOVAS_SSB = 0
    NOVAS_EMB = 12
    NOVAS_PLUTO_BARYCENTER = 13
end

@enum NovasObjectType::Int32 begin
    NOVAS_PLANET = 0
    NOVAS_EPHEM_OBJECT = 1
    NOVAS_CATALOG_OBJECT = 2
    NOVAS_ORBITAL_OBJECT = 3
end

# Structures
mutable struct CatEntry
    starname::NTuple{50, UInt8}
    catalog::NTuple{6, UInt8}
    starnumber::Int64
    ra::Float64
    dec::Float64
    promora::Float64
    promodec::Float64
    parallax::Float64
    radialvelocity::Float64
    
    CatEntry() = new(ntuple(_ -> 0x00, 50), ntuple(_ -> 0x00, 6), 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
end

mutable struct OnSurface
    latitude::Float64
    longitude::Float64
    height::Float64
    temperature::Float64
    pressure::Float64
    humidity::Float64
    
    OnSurface(latitude::Real=0.0, longitude::Real=0.0, height::Real=0.0,
              temperature::Real=10.0, pressure::Real=1010.0, humidity::Real=0.0) =
        new(latitude, longitude, height, temperature, pressure, humidity)
end

mutable struct Observer
    where::Int32
    on_surf::OnSurface
    near_earth::NTuple{3, Float64}
    sc_pos::NTuple{3, Float64}
    sc_vel::NTuple{3, Float64}
    
    Observer() = new(0, OnSurface(), ntuple(_ -> 0.0, 3), ntuple(_ -> 0.0, 3), ntuple(_ -> 0.0, 3))
end

mutable struct Object
    type::Int32
    number::Int64
    name::NTuple{50, UInt8}
    star::CatEntry
    
    Object() = new(0, 0, ntuple(_ -> 0x00, 50), CatEntry())
end

mutable struct SkyPos
    r_hat::NTuple{3, Float64}
    ra::Float64
    dec::Float64
    dis::Float64
    rv::Float64
    
    SkyPos() = new(ntuple(_ -> 0.0, 3), 0.0, 0.0, 0.0, 0.0)
end

# Helper functions
function make_cat_entry(starname::AbstractString, catalog::AbstractString, starnumber::Integer,
                        ra::Real, dec::Real, promora::Real, promodec::Real,
                        parallax::Real, radialvelocity::Real)
    star = CatEntry()
    
    star.starname = c_string_bytes(codeunits(starname), Val(50))
    star.catalog = c_string_bytes(codeunits(catalog), Val(6))

    star.starnumber = starnumber
    star.ra = ra
    star.dec = dec
    star.promora = promora
    star.promodec = promodec
    star.parallax = parallax
    star.radialvelocity = radialvelocity
    
    return star
end

"""Create a J2000 ICRS catalog object from coordinates at a TT Julian epoch (e.g. 2016.0)."""
function make_cat_object(star::CatEntry; epoch::Real=2000.0)
    catalog_star = epoch == 2000.0 ? star : propagate_catalog(star, epoch, 2000.0)
    obj = Object()
    obj.type = Int32(NOVAS_CATALOG_OBJECT)
    obj.number = star.starnumber
    obj.name = star.starname
    obj.star = catalog_star
    return obj
end

function make_planet(planet_num::NovasPlanet)
    obj = Object()
    obj.type = Int32(NOVAS_PLANET)
    obj.number = Int32(planet_num)
    return obj
end

function make_observer_on_surface(latitude::Real, longitude::Real, height::Real,
                                  temperature::Real=10.0, pressure::Real=1010.0; humidity::Real=0.0)
    return make_observer_at_site(OnSurface(latitude, longitude, height, temperature, pressure, humidity))
end

"""Return an observer at Earth's geocenter."""
make_observer_at_geocenter() = Observer()

"""Return a stationary surface observer with a copy of the supplied site and weather."""
function make_observer_at_site(site::OnSurface)
    obs = Observer()
    obs.where = 1  # NOVAS_OBSERVER_ON_EARTH
    obs.on_surf = OnSurface(site.latitude, site.longitude, site.height, site.temperature,
                            site.pressure, site.humidity)
    return obs
end

"""Return an Earth-orbit observer using geocentric true-of-date position (km) and velocity (km/s)."""
function make_observer_in_space(position::Tuple{Real, Real, Real}, velocity::Tuple{Real, Real, Real})
    obs = Observer()
    obs.where = 2  # NOVAS_OBSERVER_IN_EARTH_ORBIT
    obs.sc_pos = position
    obs.sc_vel = velocity
    return obs
end

"""Return a moving surface observer using true-of-date velocity (km/s) relative to the surface."""
function make_airborne_observer(site::OnSurface, velocity::Tuple{Real, Real, Real})
    obs = make_observer_at_site(site)
    obs.where = 3  # NOVAS_AIRBORNE_OBSERVER
    obs.sc_vel = velocity
    return obs
end

"""Return an observer with barycentric ICRS position (AU) and velocity (AU/day)."""
function make_solar_system_observer(position::Tuple{Real, Real, Real}, velocity::Tuple{Real, Real, Real})
    obs = make_observer_in_space(position, velocity)
    obs.where = 4  # NOVAS_SOLAR_SYSTEM_OBSERVER
    return obs
end

# Native layouts from SuperNOVAS 1.5.0. Public mutable records are copied
# before crossing the C boundary so nested fields are stored inline.
struct CCatEntry
    starname::NTuple{50, UInt8}
    catalog::NTuple{6, UInt8}
    starnumber::Clong
    ra::Cdouble
    dec::Cdouble
    promora::Cdouble
    promodec::Cdouble
    parallax::Cdouble
    radialvelocity::Cdouble
end

struct COnSurface
    latitude::Cdouble
    longitude::Cdouble
    height::Cdouble
    temperature::Cdouble
    pressure::Cdouble
    humidity::Cdouble
end

struct CObserver
    where::Cint
    on_surf::COnSurface
    sc_pos::NTuple{3, Cdouble}
    sc_vel::NTuple{3, Cdouble}
end

struct COrbitalSystem
    center::Cint
    plane::Cint
    system::Cint
    obliquity::Cdouble
    node::Cdouble
end

struct COrbital
    system::COrbitalSystem
    elements::NTuple{10, Cdouble}
end

struct CObject
    type::Cint
    number::Clong
    name::NTuple{50, UInt8}
    star::CCatEntry
    orbit::COrbital
end

function c_string_bytes(bytes, ::Val{N}) where N
    terminator = findfirst(iszero, bytes)
    length_bytes = isnothing(terminator) ? length(bytes) : terminator - 1
    return ntuple(i -> i <= min(length_bytes, N - 1) ? bytes[i] : 0x00, Val(N))
end

# The native catalog ID is a C long and may be narrower than a Gaia source ID.
native_catalog_id(id) = typemin(Clong) <= id <= typemax(Clong) ? Clong(id) : zero(Clong)

c_record(star::CatEntry) =
    CCatEntry(c_string_bytes(star.starname, Val(50)), c_string_bytes(star.catalog, Val(6)),
             native_catalog_id(star.starnumber), star.ra, star.dec, star.promora, star.promodec,
             star.parallax, star.radialvelocity)

c_record(site::OnSurface) =
    COnSurface(site.latitude, site.longitude, site.height, site.temperature,
               site.pressure, site.humidity)

c_record(observer::Observer) =
    CObserver(observer.where, c_record(observer.on_surf), observer.sc_pos, observer.sc_vel)

function c_record(object::Object)
    # The current public object API creates planets and catalog stars.
    orbit = COrbital(COrbitalSystem(0, 0, 0, 0, 0), ntuple(_ -> 0.0, 10))
    number = object.type == Int32(NOVAS_CATALOG_OBJECT) ? native_catalog_id(object.number) : Clong(object.number)
    return CObject(object.type, number, c_string_bytes(object.name, Val(50)),
                   c_record(object.star), orbit)
end

"""Advance an ICRS catalog entry between TT Julian epochs. Nonpositive parallax omits perspective effects."""
function propagate_catalog(star::CatEntry, from_epoch::Real, to_epoch::Real)
    isfinite(from_epoch) && isfinite(to_epoch) || throw(ArgumentError("catalog epochs must be finite"))
    light_speed = 299792.458  # km/s
    abs(star.radialvelocity) < light_speed || throw(ArgumentError("invalid catalog radial velocity"))
    from_jd = NOVAS_JD_J2000 + (from_epoch - 2000.0) * 365.25
    to_jd = NOVAS_JD_J2000 + (to_epoch - 2000.0) * 365.25
    result = Ref{CCatEntry}()
    native = c_record(star)
    known_distance = star.parallax > 0
    if !known_distance
        # A nonpositive parallax triggers SuperNOVAS's artificial distance.
        # Suppress the radial motion and keep the catalog radial velocity separately.
        native = CCatEntry(native.starname, native.catalog, native.starnumber, native.ra, native.dec,
                           native.promora, native.promodec, native.parallax, 0.0)
    end
    proper_motion_only = Cint(1)  # PROPER_MOTION leaves the ICRS axes fixed.
    status = ccall(native_symbol(:transform_cat), Cshort,
                   (Cint, Cdouble, Ref{CCatEntry}, Cdouble, Cstring, Ref{CCatEntry}),
                   proper_motion_only, from_jd, Ref(native), to_jd, C_NULL, result)
    check_status(:transform_cat, status)
    propagated = result[]
    # transform_cat projects the velocity using the input distance and Doppler
    # factor. Re-express that velocity using the new epoch's catalog quantities.
    old_factor = inv(1 - native.radialvelocity / light_speed)
    radial_speed = propagated.radialvelocity * old_factor
    new_factor = 1 + radial_speed / light_speed
    pm_scale = known_distance ? (propagated.parallax / star.parallax) * old_factor / new_factor : 1.0
    updated = CatEntry()
    updated.starname = star.starname
    updated.catalog = star.catalog
    updated.starnumber = star.starnumber
    updated.ra = propagated.ra
    updated.dec = propagated.dec
    updated.promora = propagated.promora * pm_scale
    updated.promodec = propagated.promodec * pm_scale
    updated.parallax = known_distance ? propagated.parallax : star.parallax
    updated.radialvelocity = known_distance ? radial_speed / new_factor : star.radialvelocity
    return updated
end

function star_position(operation, jd_tt, star, accuracy)
    ra, dec = Ref{Cdouble}(), Ref{Cdouble}()
    status = lock(provider_lock) do
        ccall(native_symbol(operation), Cshort,
                       (Cdouble, Ref{CCatEntry}, Cint, Ref{Cdouble}, Ref{Cdouble}),
                       jd_tt, Ref(c_record(star)), Int32(accuracy), ra, dec)
    end
    check_status(operation, status)
    return (ra=ra[], dec=dec[])
end

"""Return the apparent star position (RA in hours, Dec in degrees) for the TT Julian date."""
app_star(jd_tt::Real, star::CatEntry, accuracy::NovasAccuracy) =
    star_position(:app_star, jd_tt, star, accuracy)

"""Return the GCRS star position, including aberration, for the TT Julian date."""
virtual_star(jd_tt::Real, star::CatEntry, accuracy::NovasAccuracy) =
    star_position(:virtual_star, jd_tt, star, accuracy)

"""Return the topocentric star position. Supply TT minus UT1 in seconds."""
function topo_star(jd_tt::Real, ut1_to_tt::Real, star::CatEntry,
                   position::OnSurface, accuracy::NovasAccuracy)
    ra, dec = Ref{Cdouble}(), Ref{Cdouble}()
    status = lock(provider_lock) do
        ccall(native_symbol(:topo_star), Cshort,
                       (Cdouble, Cdouble, Ref{CCatEntry}, Ref{COnSurface}, Cint,
                        Ref{Cdouble}, Ref{Cdouble}),
                       jd_tt, ut1_to_tt, Ref(c_record(star)), Ref(c_record(position)),
                       Int32(accuracy), ra, dec)
    end
    check_status(:topo_star, status)
    return (ra=ra[], dec=dec[])
end

function surface_site(observer::Observer)
    observer.where == 1 || throw(ArgumentError("topocentric positions require a surface observer"))
    return observer.on_surf
end

topo_star(jd_tt::Real, ut1_to_tt::Real, star::CatEntry, observer::Observer,
          accuracy::NovasAccuracy) =
    topo_star(jd_tt, ut1_to_tt, star, surface_site(observer), accuracy)

"""Return the topocentric planet position and distance in AU. Supply TT minus UT1 in seconds."""
function topo_planet(jd_tt::Real, planet::Object, ut1_to_tt::Real,
                     position::OnSurface, accuracy::NovasAccuracy)
    ra, dec, distance = Ref{Cdouble}(), Ref{Cdouble}(), Ref{Cdouble}()
    status = lock(provider_lock) do
        ccall(native_symbol(:topo_planet), Cshort,
                       (Cdouble, Ref{CObject}, Cdouble, Ref{COnSurface}, Cint,
                        Ref{Cdouble}, Ref{Cdouble}, Ref{Cdouble}),
                       jd_tt, Ref(c_record(planet)), ut1_to_tt, Ref(c_record(position)),
                       Int32(accuracy), ra, dec, distance)
    end
    check_status(:topo_planet, status)
    return (ra=ra[], dec=dec[], distance=distance[])
end

topo_planet(jd_tt::Real, planet::Object, ut1_to_tt::Real, observer::Observer,
            accuracy::NovasAccuracy) =
    topo_planet(jd_tt, planet, ut1_to_tt, surface_site(observer), accuracy)

# Keep the original Julia calling convention for existing callers.
topo_planet(jd_tt::Real, planet::Object, ::Object, ut1_to_tt::Real, observer::Observer,
            accuracy::NovasAccuracy) =
    topo_planet(jd_tt, planet, ut1_to_tt, observer, accuracy)

"""Convert equatorial to horizontal coordinates. Polar motion is in arcseconds."""
function equ2hor(jd_ut1::Real, ut1_to_tt::Real, accuracy::NovasAccuracy,
                 x_pole::Real, y_pole::Real, location::OnSurface, ra::Real, dec::Real,
                 ref_option::Integer)
    zd, az = Ref{Cdouble}(), Ref{Cdouble}()
    rar, decr = Ref{Cdouble}(), Ref{Cdouble}()
    status = ccall(native_symbol(:equ2hor), Cint,
                   (Cdouble, Cdouble, Cint, Cdouble, Cdouble, Ref{COnSurface},
                    Cdouble, Cdouble, Cint, Ref{Cdouble}, Ref{Cdouble},
                    Ref{Cdouble}, Ref{Cdouble}),
                   jd_ut1, ut1_to_tt, Int32(accuracy), x_pole, y_pole, Ref(c_record(location)),
                   ra, dec, ref_option, zd, az, rar, decr)
    check_status(:equ2hor, status)
    return (zenith_distance=zd[], azimuth=az[], ra_refracted=rar[], dec_refracted=decr[])
end

"""Convert a calendar date to Julian date in the same time scale as the input."""
function julian_date(year::Integer, month::Integer, day::Integer, hour::Real)
    return ccall(native_symbol(:julian_date), Cdouble,
                 (Cshort, Cshort, Cshort, Cdouble), year, month, day, hour)
end

function cal_date(tjd::Real)
    isfinite(tjd) || throw(ArgumentError("Julian date must be finite"))
    year, month, day = Ref{Cshort}(), Ref{Cshort}(), Ref{Cshort}()
    hour = Ref{Cdouble}()
    status = ccall(native_symbol(:cal_date), Cint,
                   (Cdouble, Ref{Cshort}, Ref{Cshort}, Ref{Cshort}, Ref{Cdouble}),
                   tjd, year, month, day, hour)
    check_status(:cal_date, status)
    return (year=Int(year[]), month=Int(month[]), day=Int(day[]), hour=hour[])
end

include("ephemeris.jl")
include("frames.jl")

export virtual_star
export NovasAccuracy, NOVAS_REDUCED_ACCURACY, NOVAS_FULL_ACCURACY
export NovasEquator, NOVAS_MEAN_EQUATOR, NOVAS_TRUE_EQUATOR, NOVAS_GCRS_EQUATOR
export NovasReferenceSystem, NOVAS_ICRS, NOVAS_GCRS, NOVAS_CIRS, NOVAS_J2000, NOVAS_MOD, NOVAS_TOD
export NovasPlanet, NOVAS_MERCURY, NOVAS_VENUS, NOVAS_EARTH, NOVAS_MARS
export NOVAS_JUPITER, NOVAS_SATURN, NOVAS_URANUS, NOVAS_NEPTUNE, NOVAS_PLUTO
export NOVAS_SUN, NOVAS_MOON, NOVAS_SSB, NOVAS_EMB
export NovasObjectType, NOVAS_PLANET, NOVAS_EPHEM_OBJECT, NOVAS_CATALOG_OBJECT

export CatEntry, OnSurface, Observer, Object, SkyPos
export make_cat_entry, make_cat_object, make_planet, make_observer_on_surface
export propagate_catalog, make_observer_at_geocenter, make_observer_at_site, make_observer_in_space
export make_airborne_observer, make_solar_system_observer
export app_star, topo_star, topo_planet, equ2hor, julian_date, cal_date
export NOVAS_JD_J2000, NOVAS_AU, NovasError
export NOVAS_TIRS, NOVAS_ITRS, NOVAS_PLUTO_BARYCENTER

end # module
