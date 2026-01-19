using SuperNOVAS

# Example 1: Calculate apparent position of a star
function example_star_position()
    println("=== Example 1: Star Apparent Position ===")
    
    # Create a catalog entry for a star (e.g., Sirius)
    # RA: 6h 45m 8.9s = 6.7524722 hours
    # Dec: -16° 42' 58" = -16.716111 degrees
    star = make_cat_entry(
        "Sirius",           # Name
        "HIP",              # Catalog
        32349,              # Star number
        6.7524722,          # RA in hours
        -16.716111,         # Dec in degrees
        -546.01 / 3600.0,   # Proper motion in RA (mas/yr -> deg/yr)
        -1223.08 / 3600.0,  # Proper motion in Dec (mas/yr -> deg/yr)
        379.21,             # Parallax in mas
        -5.5                # Radial velocity in km/s
    )
    
    # Calculate Julian Date for January 1, 2024, 0h UT
    jd_tt = julian_date(2024, 1, 1, 0.0)
    
    # Get apparent position
    result = app_star(jd_tt, star, NOVAS_FULL_ACCURACY)
    
    println("Sirius apparent position:")
    println("  RA:  $(result.ra) hours")
    println("  Dec: $(result.dec) degrees")
    println()
end

# Example 2: Topocentric position of a star
function example_topocentric_star()
    println("=== Example 2: Topocentric Star Position ===")
    
    # Create observer at Greenwich Observatory
    # Latitude: 51.4769° N, Longitude: 0.0005° W, Height: 46m
    observer = make_observer_on_surface(
        51.4769,    # Latitude in degrees
        -0.0005,    # Longitude in degrees (West is negative)
        46.0,       # Height in meters
        15.0,       # Temperature in Celsius
        1013.25     # Pressure in millibars
    )
    
    # Star: Polaris
    polaris = make_cat_entry(
        "Polaris",
        "HIP",
        11767,
        2.530301028,    # RA in hours
        89.264109444,   # Dec in degrees
        44.22 / 3600.0, # Proper motion RA
        -11.74 / 3600.0,# Proper motion Dec
        7.56,           # Parallax
        -17.4           # Radial velocity
    )
    
    # Calculate for a specific time
    jd_tt = julian_date(2024, 6, 15, 20.0)  # June 15, 2024, 20:00 UT
    ut1_to_tt = 69.0  # Approximate UT1-TT difference in seconds
    
    result = topo_star(jd_tt, ut1_to_tt, polaris, observer, NOVAS_FULL_ACCURACY)
    
    println("Polaris topocentric position from Greenwich:")
    println("  RA:  $(result.ra) hours")
    println("  Dec: $(result.dec) degrees")
    println()
end

# Example 3: Convert between coordinate systems
function example_coordinate_conversion()
    println("=== Example 3: Equatorial to Horizontal Coordinates ===")
    
    # Observer location (Mauna Kea, Hawaii)
    location = OnSurface()
    location.latitude = 19.8207    # degrees North
    location.longitude = -155.4681 # degrees West
    location.height = 4205.0       # meters
    location.temperature = 0.0     # Celsius
    location.pressure = 600.0      # millibars
    
    # Time of observation
    jd_ut1 = julian_date(2024, 3, 20, 6.0)  # March 20, 2024, 6:00 UT1
    ut1_to_tt = 69.0
    
    # Celestial coordinates to convert (e.g., Betelgeuse)
    ra = 5.91952500   # hours
    dec = 7.40703889  # degrees
    
    # Polar motion (would normally get from IERS)
    x_pole = 0.0  # arcseconds
    y_pole = 0.0  # arcseconds
    
    # Convert to horizontal coordinates (with refraction)
    result = equ2hor(jd_ut1, ut1_to_tt, NOVAS_FULL_ACCURACY,
                     x_pole, y_pole, location, ra, dec, 1)
    
    # Calculate altitude from zenith distance
    altitude = 90.0 - result.zenith_distance
    
    println("Equatorial to Horizontal conversion:")
    println("  Input RA:  $ra hours")
    println("  Input Dec: $dec degrees")
    println("  Azimuth:   $(result.azimuth) degrees")
    println("  Altitude:  $altitude degrees")
    println("  Zenith Distance: $(result.zenith_distance) degrees")
    println()
end

# Example 4: Work with planets
function example_planet_position()
    println("=== Example 4: Planet Position ===")
    
    # Create objects for Mars and Earth
    mars = make_planet(NOVAS_MARS)
    earth = make_planet(NOVAS_EARTH)
    
    # Observer on Earth (Paris Observatory)
    observer = make_observer_on_surface(
        48.8366,    # Latitude
        2.3371,     # Longitude
        67.0        # Height in meters
    )
    
    # Time
    jd_tt = julian_date(2024, 7, 1, 0.0)
    ut1_to_tt = 69.0
    
    println("Mars topocentric position from Paris:")
    println("  Time: July 1, 2024, 0:00 UT")
    println("  NOTE: This requires a planet ephemeris provider to be configured.")
    println("        See SuperNOVAS documentation on ephemeris integration.")
    println()
    
    # Uncomment when ephemeris provider is available:
    # result = topo_planet(jd_tt, mars, earth, ut1_to_tt, observer, NOVAS_FULL_ACCURACY)
    # println("  RA:  $(result.ra) hours")
    # println("  Dec: $(result.dec) degrees")
    # println("  Distance: $(result.distance) AU")
end

# Example 5: Date/time utilities
function example_date_utilities()
    println("=== Example 5: Date/Time Utilities ===")
    
    # Convert calendar date to Julian Date
    jd = julian_date(2024, 12, 25, 12.5)
    println("December 25, 2024, 12:30 UT = JD $jd")
    
    # Convert Julian Date back to calendar
    cal = cal_date(jd)
    println("JD $jd = $(cal.year)-$(cal.month)-$(cal.day) $(cal.hour) hours")
    println()
end

# Run all examples
function run_all_examples()
    println("\n" * "="^60)
    println("SuperNOVAS.jl Examples")
    println("="^60 * "\n")
    
    example_star_position()
    example_topocentric_star()
    example_coordinate_conversion()
    example_planet_position()
    example_date_utilities()
    
    println("="^60)
    println("Examples complete!")
    println("="^60 * "\n")
end

# Run if executed directly
if abspath(PROGRAM_FILE) == @__FILE__
    run_all_examples()
end
