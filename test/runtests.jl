using SuperNOVAS
using Test

@testset verbose=true "SuperNOVAS.jl" begin
    
    @testset "Library Loading" begin
        @test !isempty(SuperNOVAS.libsupernovas[])
        @test SuperNOVAS.libsupernovas[] isa String
    end
    
    @testset "Date Conversions" begin
        # Test Julian Date calculation
        jd = julian_date(2000, 1, 1, 12.0)
        @test jd ≈ NOVAS_JD_J2000 rtol=1e-6
        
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
    
    @testset "Star Position Functions" begin
        # Create a test star
        star = make_cat_entry(
            "TestStar",
            "HIP",
            1,
            6.0,      # RA in hours
            -15.0,    # Dec in degrees
            0.01,     # Small proper motion in RA (deg/yr)
            -0.02,    # Small proper motion in Dec (deg/yr)
            10.0,     # Some parallax (mas)
            0.0       # No radial velocity
        )
        
        jd_tt = julian_date(2024, 1, 1, 0.0)
        
        # All star position functions require ephemeris for Earth position
        # Mark as broken until user configures an ephemeris provider
        @test begin
            result = virtual_star(jd_tt, star,NOVAS_FULL_ACCURACY)
            isfinite(result.ra) && isfinite(result.dec)
        end
        
        @test begin
            result = app_star(jd_tt, star,NOVAS_FULL_ACCURACY)
            isfinite(result.ra) && isfinite(result.dec)
        end
        
        # At least verify the catalog entry was created correctly
        @test star.ra == 6.0
        @test star.dec == -15.0
        @test star.promora ≈ 0.01
        @test star.promodec ≈ -0.02
        @test star.parallax ≈ 10.0
    end
    
    @testset "Constants" begin
        # Test that constants are defined
        @test NOVAS_JD_J2000 ≈ 2451545.0
        @test NOVAS_AU > 1.4e11  # AU in meters
        @test NOVAS_AU < 1.6e11
    end
    
    @testset "Enums" begin
        # Test accuracy enum
        @test Int32(NOVAS_REDUCED_ACCURACY) == 0
        @test Int32(NOVAS_FULL_ACCURACY) == 1
        
        # Test planet enum
        @test Int32(NOVAS_SUN) == 10
        @test Int32(NOVAS_EARTH) == 3
        @test Int32(NOVAS_MARS) == 4
        
        # Test reference system enum
        @test Int32(NOVAS_ICRS) == 0
        @test Int32(NOVAS_GCRS) == 1
    end
end

println("\nAll tests passed! ✓")