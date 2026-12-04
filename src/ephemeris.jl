const calceph_library = Ref{Ptr{Cvoid}}(C_NULL)
const calceph_plugin = Ref{Ptr{Cvoid}}(C_NULL)

mutable struct CalcephEphemeris
    handle::Ptr{Cvoid}
end

function load_optional_library!(slot, variable, candidates)
    slot[] == C_NULL || return slot[]
    override = get(ENV, variable, "")
    for path in (isempty(override) ? candidates : [override])
        handle = Libdl.dlopen_e(path)
        if handle != C_NULL
            slot[] = handle
            return handle
        end
    end
    error("Could not load the native library. Set $variable to its shared library path.")
end

"""
    open_ephemeris(path)
    open_ephemeris(f, path)

Open a CALCEPH ephemeris for use with `novas_make_frame`. Use the do-block
form for automatic cleanup, or call `close` on the returned handle.
"""
function open_ephemeris(path::AbstractString)
    isfile(path) || throw(ArgumentError("ephemeris file does not exist: $path"))
    return lock(provider_lock) do
        directory = dirname(libsupernovas[])
        calceph = load_optional_library!(calceph_library, "SUPERNOVAS_CALCEPH_LIBRARY",
                                         ["libcalceph", "calceph", joinpath(directory, "libcalceph")])
        load_optional_library!(calceph_plugin, "SUPERNOVAS_CALCEPH_PLUGIN",
                               [joinpath(directory, "libsolsys-calceph"),
                                joinpath(directory, "solsys-calceph"), "libsolsys-calceph", "solsys-calceph"])
        handle = ccall(Libdl.dlsym(calceph, :calceph_open), Ptr{Cvoid}, (Cstring,), path)
        handle == C_NULL && error("CALCEPH could not open ephemeris: $path")
        return finalizer(release_ephemeris!, CalcephEphemeris(handle))
    end
end

function open_ephemeris(f::Function, path::AbstractString)
    ephemeris = open_ephemeris(path)
    try
        return f(ephemeris)
    finally
        close(ephemeris)
    end
end

Base.isopen(ephemeris::CalcephEphemeris) = ephemeris.handle != C_NULL

function release_ephemeris!(ephemeris)
    if isopen(ephemeris)
        ccall(Libdl.dlsym(calceph_library[], :calceph_close), Cvoid,
              (Ptr{Cvoid},), ephemeris.handle)
        ephemeris.handle = C_NULL
    end
    return nothing
end

Base.close(ephemeris::CalcephEphemeris) = lock(() -> release_ephemeris!(ephemeris), provider_lock)

# The native providers are global. Limit changes to frame API calls and restore
# them before releasing the lock. Legacy place() caches ephemerides by epoch.
with_frame_provider(f, ::Nothing) = lock(f, provider_lock)

function with_frame_provider(f, ephemeris::CalcephEphemeris)
    GC.@preserve ephemeris return lock(provider_lock) do
        isopen(ephemeris) || throw(ArgumentError("CALCEPH ephemeris is closed"))
        planet = ccall(native_symbol(:get_planet_provider), Ptr{Cvoid}, ())
        planet_hp = ccall(native_symbol(:get_planet_provider_hp), Ptr{Cvoid}, ())
        minor = ccall(native_symbol(:get_ephem_provider), Ptr{Cvoid}, ())
        plugin = calceph_plugin[]
        # Where the loader exposes dependency symbols, verify that the plugin
        # resolves SuperNOVAS hooks in the same core library as this wrapper.
        plugin_hook = Libdl.dlsym_e(plugin, :get_planet_provider_hp)
        if plugin_hook != C_NULL && plugin_hook != native_symbol(:get_planet_provider_hp)
            error("The CALCEPH plugin must be linked to the loaded SuperNOVAS core library")
        end
        try
            # Set the planet provider explicitly each time. The plugin remembers
            # the last planet file, independently of SuperNOVAS provider hooks.
            for operation in (:novas_use_calceph_planets, :novas_use_calceph)
                status = ccall(Libdl.dlsym(plugin, operation), Cint,
                               (Ptr{Cvoid},), ephemeris.handle)
                check_status(operation, status)
            end
            return f()
        finally
            ccall(native_symbol(:set_planet_provider), Cint, (Ptr{Cvoid},), planet)
            ccall(native_symbol(:set_planet_provider_hp), Cint, (Ptr{Cvoid},), planet_hp)
            ccall(native_symbol(:set_ephem_provider), Cint, (Ptr{Cvoid},), minor)
        end
    end
end

export CalcephEphemeris, open_ephemeris
