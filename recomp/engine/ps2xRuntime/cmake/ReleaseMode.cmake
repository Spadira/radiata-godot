include(CheckIPOSupported)

check_ipo_supported(RESULT IPO_SUPPORTED OUTPUT IPO_ERROR)

function(EnableFastReleaseMode TargetName)
    message("> Enabling optimization for: ${TargetName}")
    if(MSVC)
        target_compile_options(${TargetName} PRIVATE
            $<$<CONFIG:Release>:
                /O2 # speed
                /Ob2 # inline aggressively
                /Oi # intrinsics
                # /GL -- whole program opt: DISABLED.  MSVC 14.34's LTCG back-end
                # (p2/main.c:224) raises C1001 Internal compiler error while
                # "Generating code" over the 9,769 generated guest functions.  The
                # victim MOVES between links (func_00304450, then func_002BB8E0),
                # so per-function #pragma optimize workarounds are unbounded --
                # each round costs a ~36 CPU-minute link just to find the next one.
                # Per-TU /O2 is retained; only cross-TU inlining is given up.
                /Gy # function-level linking
                /Gw # global data in COMDAT
                /GF # string pooling
                /Zc:inline # remove unreferenced inline
                # 12.2727: /fp:fast KEPT. The GPU kernel evaluates under GLSL `precise` (no
                # reassociation, no FMA contraction) and /fp:fast permits both, so this looked like
                # the source of the 13-byte STQ mismatch. Tested TWICE -- a file-scope
                # float_control(precise) pragma (12.2726) and a full rebuild with /fp:precise here
                # -- and the arms reported 13/19/13/17 diverging bytes at the SAME addresses in all
                # three configurations. Floating-point evaluation is not the cause; the flag stays
                # because it costs nothing to keep and the rasteriser is on a 122 ns/px path.
                /fp:fast # fast math (graphics friendly)
                /DNDEBUG
                # /arch:AVX2 -- DISABLED.  BISECTED as the sole cause of the C1001
                # ICE (p2/main.c:224).  Measured on the 8 known-failing generated
                # functions, one flag set per row:
                #     /O2 /Ob2 /Oi /Gy /Gw /GF /Zc:inline /fp:fast /GS- /Qspectre-   PASS 8  ICE 0
                #     ...same but also /arch:AVX2                                    PASS 4  ICE 4
                #     /O2 /arch:AVX2 /GS-                                            ICE
                #     /O2 /arch:AVX2                                                 OK
                #     /O2 /GS-                                                       OK
                # Dropping /arch:AVX2 alone clears all 8 with /GS- and /Ob2 retained.
                # These are scalar integer guest functions; auto-vectorisation has
                # almost nothing to work with here.  Re-enabling AVX2 for the
                # ps2_runtime target only (emulation hot paths, not generated code)
                # is a plausible perf option but is UNMEASURED -- do not assume a win.
                /GS- # Disable Buffer Security Check (faster)
                /Qspectre- # Disable Spectre mitigations (faster)
            >
        )

        if(TARGET ${TargetName})
            target_link_options(${TargetName} PRIVATE
                $<$<CONFIG:Release>:
                    # /LTCG -- removed with /GL above.  Left in, it only emits
                    # LNK4075 and cannot do anything without /GL objects.
                    /OPT:REF # remove unreferenced
                    /OPT:ICF # fold identical COMDATs
                >
            )
        endif()
    endif()

    # INTERPROCEDURAL_OPTIMIZATION_RELEASE is CMake's portable spelling of exactly
    # the /GL + /LTCG pair disabled above -- leaving it TRUE would silently put the
    # flags straight back on the command line and the C1001 ICE would return.
    if(IPO_SUPPORTED)
        set_property(TARGET ${TargetName} PROPERTY INTERPROCEDURAL_OPTIMIZATION_RELEASE FALSE)
    endif()
endfunction()