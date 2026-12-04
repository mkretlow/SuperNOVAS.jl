using SuperNOVAS

function example_star_position()
    # ICRS catalog data at J2000: RA in hours and proper motion in mas/year.
    sirius = make_cat_entry("Sirius", "HIP", 32349, 6.7524722, -16.716111,
                            -546.01, -1223.08, 379.21, -5.5)
    site = make_observer_on_surface(51.4769, -0.0005, 46.0)
    # This example starts with a calendar date already expressed in TT.
    jd_tt = julian_date(2024, 1, 1, 0)
    tt_minus_ut1 = 69.0  # Approximate for this example. Use measured DUT1 for real observations.
    accuracy = NOVAS_REDUCED_ACCURACY

    apparent = app_star(jd_tt, sirius, accuracy)
    topocentric = topo_star(jd_tt, tt_minus_ut1, sirius, site, accuracy)
    jd_ut1 = jd_tt - tt_minus_ut1 / 86400
    horizontal = equ2hor(jd_ut1, tt_minus_ut1, accuracy, 0, 0, site.on_surf,
                         topocentric.ra, topocentric.dec, 0)
    println("Sirius apparent position = ", apparent)
    println("Sirius topocentric position = ", topocentric)
    println("Sirius azimuth and altitude (degrees) = ",
            (horizontal.azimuth, 90 - horizontal.zenith_distance))
    println("TT calendar date = ", cal_date(jd_tt))
end

function example_calceph(path)
    site = make_observer_on_surface(51.4769, -0.0005, 46.0)
    # 2000-01-01 12:00 UTC, with TAI − UTC = 32 s and illustrative DUT1 = 0.1 s.
    time = novas_set_time(NOVAS_UTC, 2451545, 0.0, 32, 0.1)
    open_ephemeris(path) do ephemeris
        frame = novas_make_frame(NOVAS_FULL_ACCURACY, site, time; ephemeris=ephemeris)
        mars = novas_sky_pos(make_planet(NOVAS_MARS), frame, NOVAS_CIRS)
        println("Mars apparent position = ", mars)
        println("Mars horizontal position = ", novas_app_to_hor(frame, NOVAS_CIRS, mars.ra, mars.dec))
    end
end

function run_all_examples(; ephemeris=nothing)
    example_star_position()
    isnothing(ephemeris) || example_calceph(ephemeris)
end

if abspath(PROGRAM_FILE) == @__FILE__
    run_all_examples(; ephemeris=isempty(ARGS) ? nothing : only(ARGS))
end
