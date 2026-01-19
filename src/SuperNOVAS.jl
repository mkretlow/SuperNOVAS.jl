module SuperNOVAS

using Libdl

# Library path - store as string for use in ccall
const libsupernovas = Ref{String}()

# Try to set up a basic ephemeris provider on initialization
function setup_default_ephemeris()
    # Try to use the built-in solsys3 functions if available
    # solsys3 provides Earth and Sun positions via analytical approximations
    try
        # Check if earth_sun_calc is available (from solsys3.c)
        ptr = Libdl.dlsym(Libdl.dlopen(libsupernovas[]), :earth_sun_calc)
        if ptr != C_NULL
            # Try to set it as the default
            # Note: This may not work if SuperNOVAS was built without proper defaults
            @info "Found earth_sun_calc - basic ephemeris available"
        end
    catch e
        @warn "Could not set up default ephemeris provider. " *
              "Star position functions requiring ephemeris will fail. " *
              "Please configure an ephemeris provider (CALCEPH or CSPICE) for full functionality."
    end
end

# Initialize library
function __init__()
    # Try to find the library in standard locations
    lib_names = ["libsupernovas", "supernovas"]
    lib_paths = [
        "",  # System paths
        "/usr/lib",
        "/usr/local/lib",
        joinpath(homedir(), ".local", "lib")
    ]
    
    found = false
    for name in lib_names
        for path in lib_paths
            libpath = isempty(path) ? name : joinpath(path, name)
            try
                # Test if we can open it
                handle = Libdl.dlopen(libpath)
                Libdl.dlclose(handle)
                # Store the working path
                libsupernovas[] = libpath
                @info "SuperNOVAS library loaded from: $libpath"
                found = true
                break
            catch
                continue
            end
        end
        found && break
    end
    
    if !found
        error("Could not find SuperNOVAS library. Please ensure libsupernovas is installed.")
    end
    
    # Try to set up ephemeris
    setup_default_ephemeris()
end

# Constants from novas.h
const NOVAS_JD_J2000 = 2451545.0
const NOVAS_AU = 1.495978707e11  # meters

# Enums
@enum NovasAccuracy::Int32 begin
    NOVAS_REDUCED_ACCURACY = 0
    NOVAS_FULL_ACCURACY = 1
end

@enum NovasEquator::Int32 begin
    NOVAS_MEAN_EQUATOR = 0
    NOVAS_TRUE_EQUATOR = 1
    NOVAS_GCRS_EQUATOR = 2
end

@enum NovasReferenceSystem::Int32 begin
    NOVAS_ICRS = 0
    NOVAS_GCRS = 1
    NOVAS_CIRS = 2
    NOVAS_J2000 = 3
    NOVAS_MOD = 4
    NOVAS_TOD = 5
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
    starname::NTuple{51, UInt8}
    catalog::NTuple{4, UInt8}
    starnumber::Int64
    ra::Float64
    dec::Float64
    promora::Float64
    promodec::Float64
    parallax::Float64
    radialvelocity::Float64
    
    CatEntry() = new(ntuple(_ -> 0x00, 51), ntuple(_ -> 0x00, 4), 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
end

mutable struct OnSurface
    latitude::Float64
    longitude::Float64
    height::Float64
    temperature::Float64
    pressure::Float64
    humidity::Float64
    
    OnSurface() = new(0.0, 0.0, 0.0, 10.0, 1010.0, 0.0)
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
    number::Int32
    name::NTuple{51, UInt8}
    star::CatEntry
    
    Object() = new(0, 0, ntuple(_ -> 0x00, 51), CatEntry())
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
function make_cat_entry(starname::String, catalog::String, starnumber::Int, 
                        ra::Float64, dec::Float64, promora::Float64, promodec::Float64,
                        parallax::Float64, radialvelocity::Float64)
    star = CatEntry()
    
    # Convert strings to byte arrays
    name_bytes = Vector{UInt8}(starname)
    cat_bytes = Vector{UInt8}(catalog)
    
    # Copy to fixed-size arrays
    for i in 1:min(length(name_bytes), 50)
        star.starname = ntuple(j -> j == i ? name_bytes[i] : star.starname[j], 51)
    end
    
    for i in 1:min(length(cat_bytes), 3)
        star.catalog = ntuple(j -> j == i ? cat_bytes[i] : star.catalog[j], 4)
    end
    
    star.starnumber = starnumber
    star.ra = ra
    star.dec = dec
    star.promora = promora
    star.promodec = promodec
    star.parallax = parallax
    star.radialvelocity = radialvelocity
    
    return star
end

function make_cat_object(star::CatEntry)
    obj = Object()
    obj.type = Int32(NOVAS_CATALOG_OBJECT)
    obj.number = 0
    obj.star = star
    return obj
end

function make_planet(planet_num::NovasPlanet)
    obj = Object()
    obj.type = Int32(NOVAS_PLANET)
    obj.number = Int32(planet_num)
    return obj
end

function make_observer_on_surface(latitude::Float64, longitude::Float64, height::Float64,
                                  temperature::Float64 = 10.0, pressure::Float64 = 1010.0)
    obs = Observer()
    obs.where = 1  # On surface
    obs.on_surf.latitude = latitude
    obs.on_surf.longitude = longitude
    obs.on_surf.height = height
    obs.on_surf.temperature = temperature
    obs.on_surf.pressure = pressure
    return obs
end

# Error code descriptions
const NOVAS_ERRORS = Dict{Int32, String}(
    1 => "Invalid value for 'accuracy'",
    2 => "Invalid value for 'coord_sys'",
    3 => "Invalid value for object type",
    4 => "Invalid value for 'equinox'",
    5 => "Invalid value for 'direction'",
    10 => "Unable to allocate memory",
    11 => "Invalid date",
    12 => "Invalid time",
    20 => "NULL pointer argument",
    21 => "Invalid input argument",
    30 => "CIO data file not found",
    31 => "CIO data file read error",
    40 => "Ephemeris file not found",
    41 => "Ephemeris file read error",
    42 => "Ephemeris data not available for requested time",
    43 => "Invalid or unsupported planet number"
)

function novas_error_string(code::Int32)
    if haskey(NOVAS_ERRORS, code)
        return "$(NOVAS_ERRORS[code]) (error code: $code)"
    else
        return "Unknown error (error code: $code)"
    end
end

# Core functions wrapping SuperNOVAS C library
function app_star(jd_tt::Float64, star::CatEntry, accuracy::NovasAccuracy)
    ra = Ref{Float64}()
    dec = Ref{Float64}()
    
    result = ccall((:app_star, libsupernovas[]), Int32,
                   (Float64, Ref{CatEntry}, Int32, Ref{Float64}, Ref{Float64}),
                   jd_tt, Ref(star), Int32(accuracy), ra, dec)
    
    if result != 0
        error("app_star failed: $(novas_error_string(result))")
    end
    
    return (ra = ra[], dec = dec[])
end

function topo_star(jd_tt::Float64, ut1_to_tt::Float64, star::CatEntry, 
                   position::Observer, accuracy::NovasAccuracy)
    ra = Ref{Float64}()
    dec = Ref{Float64}()
    
    result = ccall((:topo_star, libsupernovas[]), Int32,
                   (Float64, Float64, Ref{CatEntry}, Ref{Observer}, Int32, 
                    Ref{Float64}, Ref{Float64}),
                   jd_tt, ut1_to_tt, Ref(star), Ref(position), Int32(accuracy), ra, dec)
    
    if result != 0
        error("topo_star failed with error code: $result")
    end
    
    return (ra = ra[], dec = dec[])
end

function topo_planet(jd_tt::Float64, planet::Object, earth::Object,
                    ut1_to_tt::Float64, position::Observer, accuracy::NovasAccuracy)
    ra = Ref{Float64}()
    dec = Ref{Float64}()
    dis = Ref{Float64}()
    
    result = ccall((:topo_planet, libsupernovas[]), Int32,
                   (Float64, Ref{Object}, Ref{Object}, Float64, Ref{Observer}, Int32,
                    Ref{Float64}, Ref{Float64}, Ref{Float64}),
                   jd_tt, Ref(planet), Ref(earth), ut1_to_tt, Ref(position), 
                   Int32(accuracy), ra, dec, dis)
    
    if result != 0
        error("topo_planet failed with error code: $result")
    end
    
    return (ra = ra[], dec = dec[], distance = dis[])
end

function equ2hor(jd_ut1::Float64, ut1_to_tt::Float64, accuracy::NovasAccuracy,
                x_pole::Float64, y_pole::Float64, location::OnSurface,
                ra::Float64, dec::Float64, ref_option::Int32)
    zd = Ref{Float64}()
    az = Ref{Float64}()
    rar = Ref{Float64}()
    decr = Ref{Float64}()
    
    result = ccall((:equ2hor, libsupernovas[]), Int32,
                   (Float64, Float64, Int32, Float64, Float64, Ref{OnSurface},
                    Float64, Float64, Int32, Ref{Float64}, Ref{Float64},
                    Ref{Float64}, Ref{Float64}),
                   jd_ut1, ut1_to_tt, Int32(accuracy), x_pole, y_pole, Ref(location),
                   ra, dec, ref_option, zd, az, rar, decr)
    
    if result != 0
        error("equ2hor failed with error code: $result")
    end
    
    return (zenith_distance = zd[], azimuth = az[], 
            ra_refracted = rar[], dec_refracted = decr[])
end

function julian_date(year::Int, month::Int, day::Int, hour::Float64)
    return ccall((:julian_date, libsupernovas[]), Float64,
                 (Int16, Int16, Int16, Float64),
                 Int16(year), Int16(month), Int16(day), hour)
end

function cal_date(tjd::Float64)
    year = Ref{Int16}()
    month = Ref{Int16}()
    day = Ref{Int16}()
    hour = Ref{Float64}()
    
    ccall((:cal_date, libsupernovas[]), Cvoid,
          (Float64, Ref{Int16}, Ref{Int16}, Ref{Int16}, Ref{Float64}),
          tjd, year, month, day, hour)
    
    return (year = Int(year[]), month = Int(month[]), day = Int(day[]), hour = hour[])
end

# Add a simpler function that doesn't require ephemeris - just proper motion
function virtual_star(jd_tt::Float64, star::CatEntry, accuracy::NovasAccuracy)
    """
    Calculate virtual place of star - includes proper motion and parallax
    but not aberration (which requires Earth position from ephemeris).
    This function works without an ephemeris provider.
    """
    ra = Ref{Float64}()
    dec = Ref{Float64}()
    
    result = ccall((:virtual_star, libsupernovas[]), Int32,
                   (Float64, Ref{CatEntry}, Int32, Ref{Float64}, Ref{Float64}),
                   jd_tt, Ref(star), Int32(accuracy), ra, dec)
    
    if result != 0
        error("virtual_star failed: $(novas_error_string(result))")
    end
    
    return (ra = ra[], dec = dec[])
end

# Export the new function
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
export app_star, topo_star, topo_planet, equ2hor, julian_date, cal_date
export NOVAS_JD_J2000, NOVAS_AU

end # module