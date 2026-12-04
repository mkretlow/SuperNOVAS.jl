using SuperNOVAS
using Test

@testset "SuperNOVAS.jl" begin
    
    @testset "Library Loading" begin
        @test !isempty(SuperNOVAS.libsupernovas[])
        @test SuperNOVAS.libsupernovas[] isa String
    end
    
    @testset "Date Conversions" begin
        # Test Julian Date calculation
        jd = julian_date(2000, 1, 1, 12.0)
        @test jd == NOVAS_JD_J2000
        
        # Test round-trip conversion
        jd_test = julian_date(2024, 6, 15, 18.5)
        cal = cal_date(jd_test)
        @test cal.year == 2024
        @test cal.month == 6
        @test cal.day == 15
        @test cal.hour ≈ 18.5 rtol=1e-6
    end
    
    @testset "Catalog Entry Creation" begin
        star = make_cat_entry(
            "TestStar",
            "TST",
            1,
            10.0,
            20.0,
            0.1,
            0.2,
            50.0,
            -10.0
        )
        
        @test star.ra ≈ 10.0
        @test star.dec ≈ 20.0
        @test star.promora ≈ 0.1
        @test star.promodec ≈ 0.2
        @test star.parallax ≈ 50.0
        @test star.radialvelocity ≈ -10.0
        @test star.starnumber == 1
    end
    
    @testset "Observer Creation" begin
        # Test surface observer
        obs = make_observer_on_surface(45.0, -75.0, 100.0, 20.0, 1000.0)
        @test obs.where == 1  # On surface
        @test obs.on_surf.latitude ≈ 45.0
        @test obs.on_surf.longitude ≈ -75.0
        @test obs.on_surf.height ≈ 100.0
        @test obs.on_surf.temperature ≈ 20.0
        @test obs.on_surf.pressure ≈ 1000.0
    end
    
    @testset "Object Creation" begin
        # Test catalog object
        star = make_cat_entry("Test", "CAT", 1, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
        obj = make_cat_object(star)
        @test obj.type == Int32(NOVAS_CATALOG_OBJECT)
        
        # Test planet object
        mars = make_planet(NOVAS_MARS)
        @test mars.type == Int32(NOVAS_PLANET)
        @test mars.number == Int32(NOVAS_MARS)
    end

    @testset "ICRS catalog epochs" begin
        source_id = 4472832130942575872
        barnard = make_cat_entry("Barnard", "GAIA", source_id, 269.44850252 / 15, 4.73942013,
                                 -801.55, 10362.39, 546.98, -110)
        object = make_cat_object(barnard; epoch=2016)
        j2000 = object.star
        @test j2000.starnumber == object.number == source_id
        @test j2000.ra ≈ 17.963471474995039 atol=1e-12 rtol=0
        @test j2000.dec ≈ 4.693427222178672 atol=1e-12 rtol=0
        @test j2000.parallax ≈ 546.4420208525543 atol=1e-9 rtol=0
        @test isfinite(app_star(NOVAS_JD_J2000, j2000, NOVAS_REDUCED_ACCURACY).ra)

        restored = propagate_catalog(j2000, 2000, 2016)
        for field in (:ra, :dec, :promora, :promodec, :parallax, :radialvelocity)
            @test getproperty(restored, field) ≈ getproperty(barnard, field) atol=1e-9 rtol=0
        end
        distant = make_cat_entry("Distant", "GAIA", source_id, 3.2, 20, -14, 8, -0.5, 28)
        propagated = propagate_catalog(distant, 2016, 2000)
        @test (propagated.parallax, propagated.radialvelocity) == (-0.5, 28.0)
        @test propagated.ra ≈ 3.2 + (16 * 14) / (3.6e6 * 15 * cosd(20)) atol=1e-10 rtol=0
    end

    @testset "Observer constructors" begin
        surface = OnSurface(51.4769, -0.0005, 46, 10, 1013.25, 50)
        site = make_observer_at_site(surface)
        @test site.on_surf.humidity == 50
        @test site.on_surf !== surface
        @test make_observer_on_surface(51, 0, 45; humidity=50).on_surf.humidity == 50
        @test make_observer_at_geocenter().where == 0
        @test make_observer_in_space((6500, 0, 0), (0, 7.7, 0)).sc_pos == (6500, 0, 0)
        @test make_airborne_observer(surface, (0.25, 0, 0)).sc_vel == (0.25, 0, 0)
        @test make_solar_system_observer((1, 0, 0), (0, 0.02, 0)).where == 4
    end
    
    @testset "Legacy positions against SuperNOVAS 1.5.0" begin
        star = make_cat_entry("Sirius", "HIP", 32349, 6.7524722, -16.716111,
                              -546.01, -1223.08, 379.21, -5.5)
        observer = make_observer_on_surface(51.4769, -0.0005, 46.0, 15.0, 1013.25)
        jd_tt = julian_date(2024, 1, 1, 0)
        accuracy = NOVAS_REDUCED_ACCURACY

        apparent = app_star(jd_tt, star, accuracy)
        @test apparent.ra ≈ 6.770405653871 atol=1e-9
        @test apparent.dec ≈ -16.748786041588 atol=1e-9
        virtual = virtual_star(jd_tt, star, accuracy)
        @test virtual.ra ≈ 6.752620334793 atol=1e-9
        @test virtual.dec ≈ -16.724637570001 atol=1e-9
        topocentric = topo_star(jd_tt, 69, star, observer, accuracy)
        @test topocentric.ra ≈ 6.770409514505 atol=1e-9
        @test topocentric.dec ≈ -16.748785573245 atol=1e-9
        horizontal = equ2hor(jd_tt - 69 / 86400, 69, accuracy, 0, 0,
                             observer.on_surf, 6.75, -16.7, 0)
        @test horizontal.azimuth ≈ 178.568489909083 atol=1e-9
        @test horizontal.zenith_distance ≈ 68.187695640584 atol=1e-9
    end

    @testset "Time and frames" begin
        time = novas_set_time(NOVAS_UTC, 2451545, 0, 32, 0.1)
        @test novas_get_time(time, NOVAS_TT) ≈ 2451545 + 64.184 / 86400 atol=1e-9 rtol=0
        @test novas_get_time(time, NOVAS_UTC) == 2451545
        @test novas_get_split_time(time, NOVAS_TT).day == 2451545
        @test novas_diff_time(novas_offset_time(time, 1.5), time) ≈ 1.5 atol=1e-10
        @test_throws ArgumentError novas_set_time(NOVAS_TT, 2451545, NaN, 32, 0.1)
        observer = make_observer_on_surface(51.4769, -0.0005, 46.0, 10.0, 0.0)
        star = make_cat_object(make_cat_entry("Gaia-like", "GAIA", 42, 3.2, 20, 0, 0, 10, 0))
        frame = novas_make_frame(NOVAS_REDUCED_ACCURACY, observer, time)
        sky = novas_sky_pos(star, frame, NOVAS_CIRS)
        horizontal = novas_app_to_hor(frame, NOVAS_CIRS, sky.ra, sky.dec)
        inverse = novas_hor_to_app(frame, horizontal.azimuth, horizontal.elevation, NOVAS_CIRS)
        @test inverse.ra ≈ sky.ra atol=1e-10
        @test inverse.dec ≈ sky.dec atol=1e-10
        relocated = novas_change_observer(frame, Observer())
        @test novas_sky_pos(star, relocated, NOVAS_CIRS).direction != sky.direction
        geometric = novas_geom_posvel(star, frame, NOVAS_ICRS)
        @test all(isfinite, geometric.position)
        @test all(isfinite, geometric.velocity)
        @test_throws NovasError topo_planet(2451545, make_planet(NOVAS_MARS), 64, observer,
                                           NOVAS_REDUCED_ACCURACY)

        fixture = get(ENV, "SUPERNOVAS_TEST_EPHEMERIS", "")
        if !isempty(fixture)
            @testset "CALCEPH and native C reference" begin
                @test_throws ArgumentError open_ephemeris(joinpath(fixture, "missing.bsp"))
                native_frame = open_ephemeris(fixture) do ephemeris
                    @test isopen(ephemeris)
                    full = novas_make_frame(NOVAS_FULL_ACCURACY, observer, time; ephemeris=ephemeris)
                    apparent = novas_sky_pos(star, full, NOVAS_CIRS)
                    @test apparent.ra ≈ 3.200250158809645 atol=1e-9 rtol=0
                    @test apparent.dec ≈ 19.99891454427519 atol=1e-8 rtol=0
                    observed = novas_app_to_hor(full, NOVAS_CIRS, apparent.ra, apparent.dec)
                    @test observed.azimuth ≈ 48.422194728916 atol=1e-8 rtol=0
                    @test observed.elevation ≈ -5.110321466380 atol=1e-8 rtol=0
                    mars = novas_sky_pos(make_planet(NOVAS_MARS), full, NOVAS_CIRS)
                    @test mars.ra ≈ 22.03473638816336 atol=1e-9 rtol=0
                    @test mars.dec ≈ -13.18359366261933 atol=1e-8 rtol=0
                    @test mars.distance ≈ 1.849678802107877 atol=1e-9 rtol=0
                    full
                end
                @test !isopen(native_frame.ephemeris)
                close(native_frame.ephemeris)
                @test_throws ArgumentError novas_sky_pos(star, native_frame, NOVAS_CIRS)
                @test novas_sky_pos(star, frame, NOVAS_CIRS) == sky
                open_ephemeris(fixture) do ephemeris
                    outside = novas_set_time(NOVAS_TT, 2451600, 32, 0)
                    @test_throws NovasError novas_make_frame(
                        NOVAS_FULL_ACCURACY, observer, outside; ephemeris=ephemeris)
                    @test novas_sky_pos(star, frame, NOVAS_CIRS) == sky
                    recovered = novas_make_frame(NOVAS_FULL_ACCURACY, observer, time; ephemeris=ephemeris)
                    @test novas_sky_pos(star, recovered, NOVAS_CIRS).ra ≈ 3.200250158809645 atol=1e-9
                end
            end
        end
    end

    @testset "Polar motion, frame transforms, and refraction against C" begin
        time = novas_set_time(NOVAS_UTC, 2451545, 0, 32, 0.1)
        site = make_observer_on_surface(51.4769, -0.0005, 46, 10, 1013.25; humidity=50)
        frame = novas_make_frame(NOVAS_REDUCED_ACCURACY, site, time, 120, -245)
        star = make_cat_object(make_cat_entry("Visible", "GAIA", 42, 18.6, 25, 0, 0, 10, 0))
        transform = novas_make_transform(frame, NOVAS_TIRS, NOVAS_ITRS)
        inverse = novas_invert_transform(transform)
        @test inverse.from_system == NOVAS_ITRS
        @test inverse.to_system == NOVAS_TIRS

        tirs = novas_sky_pos(star, frame, NOVAS_TIRS)
        itrs = novas_transform_sky_pos(tirs, transform)
        @test itrs == novas_sky_pos(star, frame, NOVAS_ITRS)
        @test itrs.ra ≈ 23.902234349400594 atol=1e-10 rtol=0
        @test itrs.dec ≈ 25.000910352470363 atol=1e-10 rtol=0
        @test itrs.distance == tirs.distance
        @test itrs.radial_velocity == tirs.radial_velocity
        back = novas_transform_vector(itrs.direction, inverse)
        @test all(isapprox.(back, tirs.direction; atol=1e-12, rtol=0))

        geometric = novas_geom_posvel(star, frame, NOVAS_ITRS)
        expected = (18687671.066002075, -476356.2495755384, 8717554.982405793)
        @test all(isapprox.(geometric.position, expected; atol=1e-5, rtol=0))

        optical = novas_app_to_hor(frame, NOVAS_ITRS, itrs.ra, itrs.dec; refraction=:optical)
        vacuum = novas_app_to_hor(frame, NOVAS_ITRS, itrs.ra, itrs.dec)
        @test optical.azimuth ≈ 182.97870138667244 atol=1e-9 rtol=0
        @test optical.elevation ≈ 63.50856418867903 atol=1e-9 rtol=0
        @test optical.elevation > vacuum.elevation
        unrefracted = novas_hor_to_app(frame, optical.azimuth, optical.elevation, NOVAS_ITRS;
                                       refraction=:optical)
        @test unrefracted.ra ≈ itrs.ra atol=1e-9 rtol=0
        @test unrefracted.dec ≈ itrs.dec atol=1e-8 rtol=0

        wave = novas_app_to_hor(frame, NOVAS_ITRS, itrs.ra, itrs.dec; refraction=:wave)
        @test wave.elevation ≈ 63.508331882106617 atol=1e-9 rtol=0
        wave_inverse = novas_hor_to_app(frame, wave.azimuth, wave.elevation, NOVAS_ITRS; refraction=:wave)
        @test wave_inverse.ra ≈ itrs.ra atol=1e-9 rtol=0
        @test wave_inverse.dec ≈ itrs.dec atol=1e-8 rtol=0
    end

    @testset "Constants" begin
        # Test that constants are defined
        @test NOVAS_JD_J2000 ≈ 2451545.0
        @test NOVAS_AU > 1.4e11  # AU in meters
        @test NOVAS_AU < 1.6e11
    end
    
    @testset "Enums" begin
        # Test accuracy enum
        @test Int32(NOVAS_REDUCED_ACCURACY) == 1
        @test Int32(NOVAS_FULL_ACCURACY) == 0
        
        # Test planet enum
        @test Int32(NOVAS_SUN) == 10
        @test Int32(NOVAS_EARTH) == 3
        @test Int32(NOVAS_MARS) == 4
        
        # Test reference system enum
        @test Int32(NOVAS_ICRS) == 3
        @test Int32(NOVAS_GCRS) == 0
    end
end
