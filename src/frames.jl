@enum NovasTimescale::Int32 begin
    NOVAS_TCB = 0
    NOVAS_TDB = 1
    NOVAS_TCG = 2
    NOVAS_TT = 3
    NOVAS_TAI = 4
    NOVAS_GPS = 5
    NOVAS_UTC = 6
    NOVAS_UT1 = 7
end

struct NovasTimespec
    ijd_tt::Clong
    fjd_tt::Cdouble
    tt2tdb::Cdouble
    ut1_to_tt::Cdouble
    dut1::Cdouble
end

struct CPlanetBundle
    mask::Cint
    pos::NTuple{14, NTuple{3, Cdouble}}
    vel::NTuple{14, NTuple{3, Cdouble}}
end

struct CFrame
    state::UInt64
    accuracy::Cint
    time::NovasTimespec
    observer::CObserver
    mobl::Cdouble
    tobl::Cdouble
    ee::Cdouble
    dpsi0::Cdouble
    deps0::Cdouble
    dx::Cdouble
    dy::Cdouble
    era::Cdouble
    gst::Cdouble
    obs_pos::NTuple{3, Cdouble}
    obs_vel::NTuple{3, Cdouble}
    v_obs::Cdouble
    beta::Cdouble
    gamma::Cdouble
    sun_pos::NTuple{3, Cdouble}
    sun_vel::NTuple{3, Cdouble}
    earth_pos::NTuple{3, Cdouble}
    earth_vel::NTuple{3, Cdouble}
    icrs_to_j2000::NTuple{9, Cdouble}
    precession::NTuple{9, Cdouble}
    nutation::NTuple{9, Cdouble}
    gcrs_to_cirs::NTuple{9, Cdouble}
    planets::CPlanetBundle
end

struct NovasFrame
    native::CFrame
    ephemeris::Union{Nothing, CalcephEphemeris}
end

struct NovasTransform
    from_system::NovasReferenceSystem
    to_system::NovasReferenceSystem
    frame::CFrame
    matrix::NTuple{9, Cdouble}
end

struct CSkyPos
    r_hat::NTuple{3, Cdouble}
    ra::Cdouble
    dec::Cdouble
    dis::Cdouble
    rv::Cdouble
end

sky_result(sky::CSkyPos) = (ra=sky.ra, dec=sky.dec, distance=sky.dis, radial_velocity=sky.rv,
                            direction=sky.r_hat)

"""
    novas_set_time(scale, jd, leap_seconds, dut1)
    novas_set_time(scale, day, fraction, leap_seconds, dut1)

Construct an observation time. `leap_seconds` is TAI − UTC and `dut1` is UT1 − UTC,
both in seconds. Use the split-date form to preserve fractional-day precision.
"""
function novas_set_time(scale::NovasTimescale, day::Integer, fraction::Real,
                        leap_seconds::Integer, dut1::Real)
    isfinite(fraction) && isfinite(dut1) || throw(ArgumentError("fraction and DUT1 must be finite"))
    time = Ref{NovasTimespec}()
    status = ccall(native_symbol(:novas_set_split_time), Cint,
                   (Cint, Clong, Cdouble, Cint, Cdouble, Ref{NovasTimespec}),
                   Int32(scale), day, fraction, leap_seconds, dut1, time)
    check_status(:novas_set_split_time, status)
    return time[]
end

function novas_set_time(scale::NovasTimescale, jd::Real, leap_seconds::Integer, dut1::Real)
    day = floor(Clong, jd)
    return novas_set_time(scale, day, jd - day, leap_seconds, dut1)
end

function novas_get_time(time::NovasTimespec, scale::NovasTimescale)
    return ccall(native_symbol(:novas_get_time), Cdouble,
                 (Ref{NovasTimespec}, Cint), Ref(time), Int32(scale))
end

function novas_get_split_time(time::NovasTimespec, scale::NovasTimescale)
    day = Ref{Clong}()
    fraction = ccall(native_symbol(:novas_get_split_time), Cdouble,
                     (Ref{NovasTimespec}, Cint, Ref{Clong}), Ref(time), Int32(scale), day)
    return (day=day[], fraction=fraction)
end

function novas_offset_time(time::NovasTimespec, seconds::Real)
    isfinite(seconds) || throw(ArgumentError("time offset must be finite"))
    result = Ref{NovasTimespec}()
    status = ccall(native_symbol(:novas_offset_time), Cint,
                   (Ref{NovasTimespec}, Cdouble, Ref{NovasTimespec}), Ref(time), seconds, result)
    check_status(:novas_offset_time, status)
    return result[]
end

novas_diff_time(first::NovasTimespec, second::NovasTimespec) =
    ccall(native_symbol(:novas_diff_time), Cdouble, (Ref{NovasTimespec}, Ref{NovasTimespec}),
          Ref(first), Ref(second))

"""Create an observing frame. Supply polar motion in milliarcseconds."""
function novas_make_frame(accuracy::NovasAccuracy, observer::Observer, time::NovasTimespec,
                          xp::Real=0.0, yp::Real=0.0;
                          ephemeris::Union{Nothing, CalcephEphemeris}=nothing)
    # C leaves entries for unrequested planets untouched.
    frame = Ref(reinterpret(CFrame, zeros(UInt8, sizeof(CFrame)))[1])
    status = with_frame_provider(ephemeris) do
        ccall(native_symbol(:novas_make_frame), Cint,
              (Cint, Ref{CObserver}, Ref{NovasTimespec}, Cdouble, Cdouble, Ref{CFrame}),
              Int32(accuracy), Ref(c_record(observer)), Ref(time), xp, yp, frame)
    end
    check_status(:novas_make_frame, status)
    return NovasFrame(frame[], ephemeris)
end

function novas_change_observer(frame::NovasFrame, observer::Observer)
    result = Ref{CFrame}()
    status = with_frame_provider(frame.ephemeris) do
        ccall(native_symbol(:novas_change_observer), Cint, (Ref{CFrame}, Ref{CObserver}, Ref{CFrame}),
              Ref(frame.native), Ref(c_record(observer)), result)
    end
    check_status(:novas_change_observer, status)
    return NovasFrame(result[], frame.ephemeris)
end

function novas_geom_posvel(object::Object, frame::NovasFrame, system::NovasReferenceSystem)
    # In 1.5.0, the direct ITRS branch passes milliarcseconds to wobble(),
    # which expects arcseconds. The TIRS-to-ITRS matrix uses the frame units.
    if system == NOVAS_ITRS
        tirs = novas_geom_posvel(object, frame, NOVAS_TIRS)
        transform = novas_make_transform(frame, NOVAS_TIRS, NOVAS_ITRS)
        return (position=novas_transform_vector(tirs.position, transform),
                velocity=novas_transform_vector(tirs.velocity, transform))
    end
    position, velocity = Ref{NTuple{3, Cdouble}}(), Ref{NTuple{3, Cdouble}}()
    status = with_frame_provider(frame.ephemeris) do
        ccall(native_symbol(:novas_geom_posvel), Cint,
              (Ref{CObject}, Ref{CFrame}, Cint, Ref{NTuple{3, Cdouble}}, Ref{NTuple{3, Cdouble}}),
              Ref(c_record(object)), Ref(frame.native), Int32(system), position, velocity)
    end
    check_status(:novas_geom_posvel, status)
    return (position=position[], velocity=velocity[])
end

"""Calculate apparent RA (hours), Dec (degrees), distance (AU), and radial velocity (km/s)."""
function novas_sky_pos(object::Object, frame::NovasFrame, system::NovasReferenceSystem)
    if system == NOVAS_ITRS
        tirs = novas_sky_pos(object, frame, NOVAS_TIRS)
        return novas_transform_sky_pos(tirs, novas_make_transform(frame, NOVAS_TIRS, NOVAS_ITRS))
    end
    sky = Ref{CSkyPos}()
    status = with_frame_provider(frame.ephemeris) do
        ccall(native_symbol(:novas_sky_pos), Cint,
              (Ref{CObject}, Ref{CFrame}, Cint, Ref{CSkyPos}),
              Ref(c_record(object)), Ref(frame.native), Int32(system), sky)
    end
    check_status(:novas_sky_pos, status)
    return sky_result(sky[])
end

"""Construct a rotation between reference systems for the same observer and time."""
function novas_make_transform(frame::NovasFrame, from::NovasReferenceSystem, to::NovasReferenceSystem)
    transform = Ref{NovasTransform}()
    status = ccall(native_symbol(:novas_make_transform), Cint,
                   (Ref{CFrame}, Cint, Cint, Ref{NovasTransform}),
                   Ref(frame.native), Int32(from), Int32(to), transform)
    check_status(:novas_make_transform, status)
    return transform[]
end

function novas_invert_transform(transform::NovasTransform)
    result = Ref{NovasTransform}()
    status = ccall(native_symbol(:novas_invert_transform), Cint,
                   (Ref{NovasTransform}, Ref{NovasTransform}), Ref(transform), result)
    check_status(:novas_invert_transform, status)
    # The C function inverts the matrix and leaves the system labels in place.
    inverse = result[]
    return NovasTransform(transform.to_system, transform.from_system, inverse.frame, inverse.matrix)
end

function novas_transform_vector(vector::Tuple{Real, Real, Real}, transform::NovasTransform)
    input = Ref{NTuple{3, Cdouble}}(vector)
    result = Ref{NTuple{3, Cdouble}}()
    status = ccall(native_symbol(:novas_transform_vector), Cint,
                   (Ref{NTuple{3, Cdouble}}, Ref{NovasTransform}, Ref{NTuple{3, Cdouble}}),
                   input, Ref(transform), result)
    check_status(:novas_transform_vector, status)
    return result[]
end

"""Rotate the direction from `novas_sky_pos`, retaining distance and radial velocity."""
function novas_transform_sky_pos(sky::NamedTuple, transform::NovasTransform)
    input = CSkyPos(sky.direction, sky.ra, sky.dec, sky.distance, sky.radial_velocity)
    # C only updates direction, RA, and Dec, so initialize the other fields.
    result = Ref(input)
    status = ccall(native_symbol(:novas_transform_sky_pos), Cint,
                   (Ref{CSkyPos}, Ref{NovasTransform}, Ref{CSkyPos}),
                   Ref(input), Ref(transform), result)
    check_status(:novas_transform_sky_pos, status)
    return sky_result(result[])
end

function refraction_model(model)
    model === :none && return Ptr{Cvoid}(C_NULL)
    model === :standard && return native_symbol(:novas_standard_refraction)
    model === :optical && return native_symbol(:novas_optical_refraction)
    model === :radio && return native_symbol(:novas_radio_refraction)
    model === :wave && return native_symbol(:novas_wave_refraction)
    throw(ArgumentError("refraction must be :none, :standard, :optical, :radio, or :wave"))
end

"""Convert apparent coordinates to azimuth and elevation, in degrees."""
function novas_app_to_hor(frame::NovasFrame, system::NovasReferenceSystem,
                          ra::Real, dec::Real; refraction::Symbol=:none)
    azimuth, elevation = Ref{Cdouble}(), Ref{Cdouble}()
    status = ccall(native_symbol(:novas_app_to_hor), Cint,
                   (Ref{CFrame}, Cint, Cdouble, Cdouble, Ptr{Cvoid}, Ref{Cdouble}, Ref{Cdouble}),
                   Ref(frame.native), Int32(system), ra, dec, refraction_model(refraction),
                   azimuth, elevation)
    check_status(:novas_app_to_hor, status)
    return (azimuth=azimuth[], elevation=elevation[])
end

"""Convert azimuth and elevation in degrees to apparent RA and Dec."""
function novas_hor_to_app(frame::NovasFrame, azimuth::Real, elevation::Real,
                          system::NovasReferenceSystem; refraction::Symbol=:none)
    ra, dec = Ref{Cdouble}(), Ref{Cdouble}()
    status = ccall(native_symbol(:novas_hor_to_app), Cint,
                   (Ref{CFrame}, Cdouble, Cdouble, Ptr{Cvoid}, Cint, Ref{Cdouble}, Ref{Cdouble}),
                   Ref(frame.native), azimuth, elevation, refraction_model(refraction), Int32(system),
                   ra, dec)
    check_status(:novas_hor_to_app, status)
    return (ra=ra[], dec=dec[])
end

export NovasTimescale, NOVAS_TCB, NOVAS_TDB, NOVAS_TCG, NOVAS_TT, NOVAS_TAI, NOVAS_GPS, NOVAS_UTC, NOVAS_UT1
export NovasTimespec, novas_set_time, novas_get_time, novas_get_split_time, novas_offset_time, novas_diff_time
export NovasFrame, novas_make_frame, novas_change_observer, novas_geom_posvel, novas_sky_pos
export novas_app_to_hor, novas_hor_to_app
export NovasTransform, novas_make_transform, novas_invert_transform, novas_transform_vector, novas_transform_sky_pos
