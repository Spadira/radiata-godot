cmake_minimum_required(VERSION 3.20)

project(PS2Runtime VERSION 0.1.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

option(PS2X_ENABLE_RUNNER_UNITY_BUILD "Build ps2EntryRunner with CMake unity build" ON)
set(PS2X_RUNNER_UNITY_BUILD_BATCH_SIZE 32 CACHE STRING "Unity build batch size for ps2EntryRunner")
option(PS2X_ENABLE_RUNNER_PCH "Precompile the heavy runtime headers for ps2EntryRunner" ON)
option(PS2X_ENABLE_SCCACHE "Use sccache as compiler launcher when available" ON)

option(PS2X_ENABLE_RUNTIME_LOGS "Enable PS2 runtime logs" OFF)
option(PS2X_ENABLE_AGRESSIVE_LOGS "Enable very verbose/agressive PS2 runtime logs" OFF)
option(PS2X_ENABLE_IOP_RPC_TRACE "Log unhandled IOP/SIF RPC trace suggestions" ON)
option(PS2X_STRICT_RETURN_DIAGNOSTICS "Route generated JR $ra returns through runtime branch diagnostics" OFF)
option(PS2X_SHOW_WINDOWS_CONSOLE "Show a console window for ps2EntryRunner on Windows release builds" ON)
option(PS2X_ENABLE_DEBUG_UI "Build the desktop runtime debug UI" ON)

if(PS2X_ENABLE_SCCACHE)
    find_program(PS2X_SCCACHE_PROGRAM sccache)

    if(PS2X_SCCACHE_PROGRAM)
        if(CMAKE_C_COMPILER)
            set(CMAKE_C_COMPILER_LAUNCHER "${PS2X_SCCACHE_PROGRAM}")
        endif()

        set(CMAKE_CXX_COMPILER_LAUNCHER "${PS2X_SCCACHE_PROGRAM}")
        message(STATUS "Using sccache: ${PS2X_SCCACHE_PROGRAM}")
    else()
        message(STATUS "sccache not found; continuing without compiler launcher")
    endif()
endif()

include("${CMAKE_CURRENT_SOURCE_DIR}/cmake/ReleaseMode.cmake")

set(PS2X_IS_VITA OFF)

if((CMAKE_C_COMPILER MATCHES "arm-vita-eabi") OR
    (CMAKE_CXX_COMPILER MATCHES "arm-vita-eabi"))
    set(PS2X_IS_VITA ON)
endif()

set(PS2X_IS_ANDROID OFF)

if(ANDROID)
    set(PS2X_IS_ANDROID ON)
endif()

option(PS2X_VITA_CREATE_PACKAGE "Create Vita eboot/vpk targets" ON)
set(PS2X_VITA_APP_NAME "PS2 Retro X" CACHE STRING "Display name for the Vita bubble")
set(PS2X_VITA_TITLEID "RANJ00001" CACHE STRING "9-character Vita title id")
set(PS2X_VITA_VERSION "01.00" CACHE STRING "Vita app version")
set(PS2X_DEFAULT_BOOT_ELF "" CACHE STRING "Guest ELF path passed directly to main() when argv is unavailable")

if(PS2X_IS_VITA)
    if(NOT DEFINED ENV{VITASDK})
        message(FATAL_ERROR "VITASDK is not defined. Configure inside the VitaSDK environment or pass the Vita toolchain file.")
    endif()

    set(PS2X_VITASDK "$ENV{VITASDK}")

    if(NOT EXISTS "${PS2X_VITASDK}/share/vita.cmake")
        message(FATAL_ERROR "Could not find vita.cmake under ${PS2X_VITASDK}/share.")
    endif()

    include("${PS2X_VITASDK}/share/vita.cmake" REQUIRED)
else()
    include(FetchContent)
    set(FETCHCONTENT_QUIET FALSE)
    set(BUILD_EXAMPLES OFF CACHE BOOL "" FORCE)
    set(BUILD_GAMES OFF CACHE BOOL "" FORCE)

    if(PS2X_IS_ANDROID)
        set(PLATFORM "Android" CACHE STRING "" FORCE)
    endif()

    # ===== PLAN 12.2180 -- PHASE 0 OF THE GPU BACKEND: ASK RAYLIB FOR A 4.3 CORE CONTEXT. =====
    # The project never set OPENGL_VERSION, so the cache held OFF and raylib fell back to
    # GRAPHICS_API_OPENGL_33 (build.ninja:2651; runtime reports "Version: 3.3.0 NVIDIA", GLSL 3.30).
    # Under 3.3 every rlgl compute/SSBO body is a stub: rlLoadComputeShaderProgram returns 0
    # (rlgl.h:4457), rlLoadShaderBuffer returns 0 (:4483), and rlComputeShaderDispatch has NO #else
    # at all (:4464-4468) -- it is a silent empty function. The prototypes are unconditional, so a
    # compute backend would LINK CLEANLY AND RENDER NOTHING, with no diagnostic.
    # raylib 5.5 accepts "4.3" as a first-class enum option (CMakeOptions.txt:7); 4.3 implies 3.3
    # (rlgl.h:184-186); the define propagates PUBLIC; and the bundled glad was generated with
    # gl:core=4.3 including GL_ARB_compute_shader and GL_ARB_shader_storage_buffer_object -- the
    # entry points are already in raylib.lib, merely unpopulated.
    # FORCE is required: raylib's enum_option uses plain set(... CACHE STRING ...), which will NOT
    # overwrite the existing OPENGL_VERSION=OFF left by earlier configures.
    # Desktop only -- the Vita branch links a GXM/SDL2 raylib and Android forces PLATFORM=Android;
    # neither supports 4.3.
    set(OPENGL_VERSION "4.3" CACHE STRING "OpenGL version for raylib (GS GPU backend needs 4.3)" FORCE)
    FetchContent_Declare(
        raylib
        GIT_REPOSITORY "https://github.com/raysan5/raylib.git"
        GIT_TAG "5.5" # we will migrate to 4.2.0 later, trust me it will be better
        GIT_PROGRESS TRUE
    )
    FetchContent_MakeAvailable(raylib)

    if(PS2X_ENABLE_DEBUG_UI AND NOT PS2X_IS_ANDROID)
        FetchContent_Declare(
            imgui
            GIT_REPOSITORY https://github.com/ocornut/imgui.git
            GIT_TAG "v1.92.7-docking"
            GIT_SHALLOW TRUE
        )
        FetchContent_GetProperties(imgui)

        if(NOT imgui_POPULATED)
            FetchContent_Populate(imgui)
        endif()

        set(PS2X_IMGUI_SOURCE_DIR "${imgui_SOURCE_DIR}")

        add_library(imgui STATIC
            "${PS2X_IMGUI_SOURCE_DIR}/imgui.cpp"
            "${PS2X_IMGUI_SOURCE_DIR}/imgui_draw.cpp"
            "${PS2X_IMGUI_SOURCE_DIR}/imgui_tables.cpp"
            "${PS2X_IMGUI_SOURCE_DIR}/imgui_widgets.cpp"
            "${PS2X_IMGUI_SOURCE_DIR}/imgui_demo.cpp"
        )
        target_include_directories(imgui PUBLIC "${PS2X_IMGUI_SOURCE_DIR}")

        FetchContent_Declare(
            rlImGui
            GIT_REPOSITORY https://github.com/raylib-extras/rlImGui.git
            GIT_TAG "Raylib_5_5"
            GIT_SHALLOW TRUE
        )
        FetchContent_GetProperties(rlImGui)

        if(NOT rlimgui_POPULATED)
            FetchContent_Populate(rlImGui)
        endif()

        set(PS2X_RLIMGUI_SOURCE_DIR "${rlimgui_SOURCE_DIR}")

        add_library(rlImGui STATIC
            "${PS2X_RLIMGUI_SOURCE_DIR}/rlImGui.cpp"
        )
        target_include_directories(rlImGui PUBLIC "${PS2X_RLIMGUI_SOURCE_DIR}")
        target_link_libraries(rlImGui PUBLIC raylib imgui)
    endif()
endif()

add_library(ps2_host_backend INTERFACE)

set(PS2X_DEFAULT_BOOT_ELF_DEFINE "")

if(PS2X_DEFAULT_BOOT_ELF)
    set(PS2X_DEFAULT_BOOT_ELF_DEFINE "${PS2X_DEFAULT_BOOT_ELF}")
    string(REPLACE "\\" "\\\\" PS2X_DEFAULT_BOOT_ELF_DEFINE "${PS2X_DEFAULT_BOOT_ELF_DEFINE}")
    string(REPLACE "\"" "\\\"" PS2X_DEFAULT_BOOT_ELF_DEFINE "${PS2X_DEFAULT_BOOT_ELF_DEFINE}")
endif()

if(PS2X_IS_VITA)
    set(PS2X_VITA_PREFIX "${PS2X_VITASDK}/arm-vita-eabi")
    set(PS2X_VITA_EXTRA_INCLUDE_DIRS "" CACHE STRING "Extra include directories for Vita host dependencies")
    set(PS2X_VITA_LIBRARY_DIR "${PS2X_VITA_PREFIX}/lib")
    set(PS2X_VITA_REQUIRED_LIBRARY_NAMES
        raylib
        SDL2
        OpenSLES
        taihen_stub
        SceAppMgr_stub
        SceCtrl_stub
        SceGxm_stub
        SceCommonDialog_stub
        SceLibKernel_stub
        SceAudio_stub
        SceTouch_stub
        SceHid_stub
        SceMotion_stub
        SceSysmodule_stub
        SceIofilemgr_stub
        SceNetCtl_stub
        SceNet_stub
        SceDisplay_stub
        SceAppUtil_stub
        SceAudioIn_stub
        ScePower_stub
        SceProcessmgr_stub
        SceIme_stub
        libIMGEGL_stub_weak
        libgpu_es4_ext_stub_weak
        libGLESv2_stub_weak
        libGL_stub_weak
        libGLESv1_CM_stub_weak
    )

    set(PS2X_VITA_INCLUDE_DIRS
        "${PS2X_VITA_PREFIX}/include"
    )

    foreach(PS2X_VITA_OPTIONAL_INCLUDE_DIR IN ITEMS
        "${PS2X_VITA_PREFIX}/include/raylib"
        "${PS2X_VITA_PREFIX}/include/SDL2")
        if(EXISTS "${PS2X_VITA_OPTIONAL_INCLUDE_DIR}")
            list(APPEND PS2X_VITA_INCLUDE_DIRS "${PS2X_VITA_OPTIONAL_INCLUDE_DIR}")
        endif()
    endforeach()

    if(PS2X_VITA_EXTRA_INCLUDE_DIRS)
        list(APPEND PS2X_VITA_INCLUDE_DIRS ${PS2X_VITA_EXTRA_INCLUDE_DIRS})
    endif()

    if(NOT EXISTS "${PS2X_VITA_PREFIX}/include/SDL2/SDL.h")
        message(FATAL_ERROR
            "Missing SDL2 headers under ${PS2X_VITA_PREFIX}/include/SDL2. "
            "Quenom/raylib-5.5-vita requires SDL2 with PVR support installed into VitaSDK.")
    endif()

    if(NOT EXISTS "${PS2X_VITA_LIBRARY_DIR}")
        message(FATAL_ERROR "Missing Vita library directory: ${PS2X_VITA_LIBRARY_DIR}")
    endif()

    function(ps2x_find_vita_library out_var library_name)
        string(MAKE_C_IDENTIFIER "${library_name}" library_id)
        set(cache_var "PS2X_VITA_LIB_${library_id}")

        find_library(${cache_var}
            NAMES "${library_name}" "${library_name}.a" "lib${library_name}.a"
            PATHS "${PS2X_VITA_LIBRARY_DIR}"
            NO_DEFAULT_PATH
        )

        if(NOT ${cache_var})
            message(FATAL_ERROR
                "Could not find Vita library '${library_name}' under ${PS2X_VITA_LIBRARY_DIR}. "
                "Install Quenom/raylib-5.5-vita and its SDL2/PVR dependencies into VitaSDK first.")
        endif()

        set(${out_var} "${${cache_var}}" PARENT_SCOPE)
    endfunction()

    set(PS2X_VITA_RESOLVED_LIBRARIES "")

    foreach(PS2X_VITA_LIBRARY_NAME IN LISTS PS2X_VITA_REQUIRED_LIBRARY_NAMES)
        ps2x_find_vita_library(PS2X_VITA_LIBRARY_PATH "${PS2X_VITA_LIBRARY_NAME}")
        list(APPEND PS2X_VITA_RESOLVED_LIBRARIES "${PS2X_VITA_LIBRARY_PATH}")
    endforeach()

    target_compile_definitions(ps2_host_backend INTERFACE PLATFORM_VITA)
    target_include_directories(ps2_host_backend INTERFACE ${PS2X_VITA_INCLUDE_DIRS})
    target_link_libraries(ps2_host_backend INTERFACE
        ${PS2X_VITA_RESOLVED_LIBRARIES}
        m
        c
        pthread
    )
else()
    target_link_libraries(ps2_host_backend INTERFACE raylib)

    if(PS2X_IS_ANDROID)
        target_link_libraries(ps2_host_backend INTERFACE log android)
    endif()
endif()

if(PS2X_IS_ANDROID)
    set(PS2X_ENABLE_FFMPEG_DEFAULT OFF)
else()
    set(PS2X_ENABLE_FFMPEG_DEFAULT ON)
endif()

option(PS2X_ENABLE_FFMPEG "Enable FFmpeg-backed MPEG video decoding" ${PS2X_ENABLE_FFMPEG_DEFAULT})

if(NOT PS2X_ENABLE_FFMPEG)
    message(STATUS "FFmpeg disabled; MPEG video decode falls back to stub frames")
    add_library(ffmpeg INTERFACE)
elseif(WIN32)
    include(ExternalProject)

    set(FFMPEG_PREBUILT_TAG "n7.1-241205")
    set(FFMPEG_PREBUILT_URL
        "https://github.com/System233/ffmpeg-msvc-prebuilt/releases/download/${FFMPEG_PREBUILT_TAG}/ffmpeg-${FFMPEG_PREBUILT_TAG}-lgpl-amd64-shared.zip")

    set(FFMPEG_PREFIX_DIR "${CMAKE_BINARY_DIR}/ThirdParty/ffmpeg-prefix")
    set(FFMPEG_SOURCE_DIR "${CMAKE_SOURCE_DIR}/thirdparty_ffmpeg")
    set(FFMPEG_INCLUDE_DIR "${FFMPEG_SOURCE_DIR}/include")
    set(FFMPEG_LIB_DIR "${FFMPEG_SOURCE_DIR}/bin")
    set(FFMPEG_BIN_DIR "${FFMPEG_SOURCE_DIR}/bin")

    # The prebuilt files are kept in thirdparty_ffmpeg/, nothing is downloaded.
    add_custom_target(ffmpeg_external)

    # Link against the import libraries shipped with the Windows DLLs.
    add_library(ffmpeg_avcodec STATIC IMPORTED GLOBAL)
    set_target_properties(ffmpeg_avcodec PROPERTIES
        IMPORTED_LOCATION "${FFMPEG_LIB_DIR}/avcodec.lib"
        INTERFACE_INCLUDE_DIRECTORIES "${FFMPEG_INCLUDE_DIR}"
    )
    add_dependencies(ffmpeg_avcodec ffmpeg_external)

    add_library(ffmpeg_avformat STATIC IMPORTED GLOBAL)
    set_target_properties(ffmpeg_avformat PROPERTIES
        IMPORTED_LOCATION "${FFMPEG_LIB_DIR}/avformat.lib"
        INTERFACE_INCLUDE_DIRECTORIES "${FFMPEG_INCLUDE_DIR}"
    )
    add_dependencies(ffmpeg_avformat ffmpeg_external)

    add_library(ffmpeg_avutil STATIC IMPORTED GLOBAL)
    set_target_properties(ffmpeg_avutil PROPERTIES
        IMPORTED_LOCATION "${FFMPEG_LIB_DIR}/avutil.lib"
        INTERFACE_INCLUDE_DIRECTORIES "${FFMPEG_INCLUDE_DIR}"
    )
    add_dependencies(ffmpeg_avutil ffmpeg_external)

    add_library(ffmpeg_swresample STATIC IMPORTED GLOBAL)
    set_target_properties(ffmpeg_swresample PROPERTIES
        IMPORTED_LOCATION "${FFMPEG_LIB_DIR}/swresample.lib"
        INTERFACE_INCLUDE_DIRECTORIES "${FFMPEG_INCLUDE_DIR}"
    )
    add_dependencies(ffmpeg_swresample ffmpeg_external)

    add_library(ffmpeg_swscale STATIC IMPORTED GLOBAL)
    set_target_properties(ffmpeg_swscale PROPERTIES
        IMPORTED_LOCATION "${FFMPEG_LIB_DIR}/swscale.lib"
        INTERFACE_INCLUDE_DIRECTORIES "${FFMPEG_INCLUDE_DIR}"
    )
    add_dependencies(ffmpeg_swscale ffmpeg_external)

    add_library(ffmpeg INTERFACE)
    target_link_libraries(ffmpeg INTERFACE
        ffmpeg_avcodec
        ffmpeg_avformat
        ffmpeg_avutil
        ffmpeg_swresample
        ffmpeg_swscale
        bcrypt
        secur32
        ws2_32
        user32
        advapi32
        ole32
        shell32
    )

    set(PS2X_FFMPEG_BIN_DIR "${FFMPEG_BIN_DIR}" CACHE INTERNAL "Directory containing FFmpeg runtime DLLs")
    set(PS2X_COPY_FFMPEG_DLLS_SCRIPT
        "${CMAKE_CURRENT_SOURCE_DIR}/cmake/CopyFfmpegDlls.cmake"
        CACHE INTERNAL
        "Script used to stage FFmpeg runtime DLLs beside executables")
else()
    find_package(PkgConfig REQUIRED)
    pkg_check_modules(FFMPEG REQUIRED IMPORTED_TARGET GLOBAL
        libavcodec
        libavformat
        libavutil
        libswresample
        libswscale
    )

    add_library(ffmpeg INTERFACE)
    target_link_libraries(ffmpeg INTERFACE PkgConfig::FFMPEG)
endif()

function(ps2x_stage_ffmpeg_runtime_dlls target_name)
    if(NOT WIN32)
        return()
    endif()

    if(NOT PS2X_FFMPEG_BIN_DIR OR NOT PS2X_COPY_FFMPEG_DLLS_SCRIPT)
        return()
    endif()

    if(TARGET ffmpeg_external)
        add_dependencies(${target_name} ffmpeg_external)
    endif()

    add_custom_command(
        TARGET ${target_name} POST_BUILD
        COMMAND "${CMAKE_COMMAND}"
        "-Dsource_dir=${PS2X_FFMPEG_BIN_DIR}"
        "-Ddest_dir=$<TARGET_FILE_DIR:${target_name}>"
        -P "${PS2X_COPY_FFMPEG_DLLS_SCRIPT}"
        VERBATIM
    )
endfunction()

file(GLOB VU0_NATIVE CONFIGURE_DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/../vunative/gen/vu0_*.cpp)
file(GLOB VU1_NATIVE CONFIGURE_DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/../vunative/gen/vu1_*.cpp)
set_source_files_properties(${CMAKE_CURRENT_SOURCE_DIR}/../gssoft/gs_soft_span8.cpp PROPERTIES COMPILE_OPTIONS "/arch:AVX2;/fp:precise" SKIP_UNITY_BUILD_INCLUSION ON)
set_source_files_properties(${CMAKE_CURRENT_SOURCE_DIR}/../gssoft/gs_d3d12.cpp ${CMAKE_CURRENT_SOURCE_DIR}/../gssoft/gs_textures.cpp ${CMAKE_CURRENT_SOURCE_DIR}/src/lib/gs_window.cpp PROPERTIES SKIP_UNITY_BUILD_INCLUSION ON)
set_source_files_properties(${CMAKE_CURRENT_SOURCE_DIR}/../gssoft/gs_vulkan.cpp PROPERTIES SKIP_UNITY_BUILD_INCLUSION ON)      # VK_NO_PROTOTYPES, windows.h
add_library(ps2_runtime STATIC
    src/lib/game_overrides.cpp
    src/lib/radiata_override_support.cpp
    src/lib/gs/ps2_gif_arbiter.cpp
    src/lib/ps2_audio.cpp
    src/lib/ps2_audio_vag.cpp
    src/lib/gs/ps2_gs_memory.cpp
    src/lib/gfx_thread.cpp
    src/lib/gs/gs_frontend.cpp
    src/lib/hw_watch.cpp
    src/lib/savestate.cpp
    src/lib/player_away.cpp
    src/lib/player_turn.cpp
    src/lib/player_fixes.cpp
    src/lib/player_hooks.cpp
    src/lib/player_menu.cpp
    src/lib/player_settings.cpp
    src/lib/player_saves.cpp
    src/lib/player_battle.cpp
    src/lib/player_attacks.cpp
    src/lib/player_worn.cpp
    src/lib/player_moves.cpp
    src/lib/player_symbols.cpp
    src/lib/player_forge.cpp
    src/lib/player_sound.cpp
    src/lib/player_charge.cpp
    src/lib/player_buttons.cpp
    src/lib/player_spells.cpp
    src/lib/player_window.cpp
    src/lib/player_rumble.cpp
    src/lib/player_bridge.cpp
    src/lib/player_models.cpp
    src/lib/player_light.cpp
    src/lib/player_people.cpp
    src/lib/player_mods.cpp
    src/lib/player_music.cpp
    src/lib/player_texts.cpp
    src/lib/player_items.cpp
    src/lib/player_view.cpp
    src/lib/player_pace.cpp
    src/lib/player_voice.cpp
    src/lib/player_progressive.cpp
    src/lib/savepack.cpp
    src/lib/vu/vu1_native_run.cpp   # the VU1 programs translated to C++ (vunative/vutrans.py)
    ../vunative/vu1_table.cpp
    src/lib/vu/vu0_native_run.cpp   # the VU0 programs, the same way
    ${VU0_NATIVE}
    ${VU1_NATIVE}
    ../gssoft/gs_soft.cpp   # PS2X_GSBACKEND=soft
    ../gssoft/gs_soft_span8.cpp
    ../gssoft/gs_gpu.cpp
    ../gssoft/gs_vulkan.cpp
    src/lib/gs_window.cpp
    ../gssoft/gs_d3d12.cpp
    ../gssoft/gs_textures.cpp
    src/lib/gs/gs_cpu_backend.cpp
    src/lib/gs/gs_gl_backend.cpp   # 12.2181: GL 4.3 compute GS backend (Phase 1/2)
    src/lib/gs/gs_hybrid_backend.cpp   # 12.2383: GSRasterBackend adapter + selection point
    src/lib/gs/gs_vk_backend.cpp   # Vulkan GS backend (Phase 0); compiles to a loud refusal without headers
    src/lib/ps2_iop_host.cpp
    src/lib/ps2_memory.cpp
    src/lib/ps2_pad.cpp
    src/lib/ps2_fmv_player.cpp   # 12.3181: in-window FMV playback
    src/lib/ps2_runtime.cpp
    src/lib/ps2_vif1_interpreter.cpp
    src/lib/vu/ps2_vu1_core.cpp
    src/lib/vu/ps2_vu1_upper.cpp
    src/lib/vu/ps2_vu1_recomp.cpp
    src/lib/vu/ps2_vu1_lower.cpp
    src/lib/games_database.cpp
)

# ⭐ CONFIRMED FIX, re-applied on top of upstream (PLAN §12.57, re-applied §12.940).
#
# WITHOUT /EH, MSVC COMPILES NO UNWIND CODE, SO DESTRUCTORS DO NOT RUN DURING EXCEPTION
# PROPAGATION. This runtime's locking is entirely RAII and ThreadExitException is thrown as
# ORDINARY control flow (TerminateThread syscall 0x25, WaitSema, event-flag wait,
# throwIfTerminated), so every throw leaked whatever lock was held. A guest thread that died
# owning m_guestExecutionMutex -- a recursive_mutex owned by a dead thread -- can never release
# it, and the port wedged permanently with the lock balance pinned at +1.
#
# The compiler had been reporting this on every single build as warning C4530 ("C++ exception
# handler used, but unwind semantics are not enabled") and it was read past for an entire
# session; CMAKE_CXX_FLAGS was empty in the build directory and no /EH flag existed anywhere.
# Evidence after the fix: C4530 count 0, two 30-sample stallwatch runs with NO stall, [gatewd]
# never fires, max lock hold 164 ms (previously unbounded), ticks 22,450+ vs ~16-17k before.
#
# ⚠ MUST SURVIVE EVERY UPSTREAM MERGE. It is absent from upstream as of d74a3ce1.
target_compile_options(ps2_runtime PUBLIC
    $<$<CXX_COMPILER_ID:MSVC>:/EHsc>
)

if(PS2X_ENABLE_RUNTIME_LOGS)
    target_compile_definitions(ps2_runtime PUBLIC
        PS2_RUNTIME_LOGS=1
    )
endif()

if(PS2X_ENABLE_AGRESSIVE_LOGS)
    target_compile_definitions(ps2_runtime PUBLIC
        AGRESSIVE_LOGS=1
        PS2_FUNCTION_LOG_TRACKER=1
    )
endif()

if(PS2X_ENABLE_IOP_RPC_TRACE)
    target_compile_definitions(ps2_runtime PUBLIC
        PS2X_ENABLE_IOP_RPC_TRACE=1
    )
else()
    target_compile_definitions(ps2_runtime PUBLIC
        PS2X_ENABLE_IOP_RPC_TRACE=0
    )
endif()

if(PS2X_STRICT_RETURN_DIAGNOSTICS)
    target_compile_definitions(ps2_runtime PUBLIC
        PS2X_STRICT_RETURN_DIAGNOSTICS=1
    )
endif()

# =============================================================================================
#  VULKAN GS BACKEND -- headers and SPIR-V
# =============================================================================================
#  Why Vulkan at all, when GPU_BACKEND_PLAN.md chose GL 4.3: PCSX2's GS renderer is Vulkan, and
#  PCSX2 is this project's practical GS specification -- checked, no GS User's Manual exists on
#  this machine (gsknhow.pdf is 190 lines with no COLCLAMP/FBA/CLUT/blend text). Matching the
#  oracle's API turns it from a thing to compare against into a reference to read.
#
#  ⚠ HEADERS ONLY. gs_vk_backend.cpp loads vulkan-1.dll dynamically (VK_NO_PROTOTYPES), so the
#  binary does NOT link vulkan-1.lib and still runs on a machine with no SDK -- it refuses loudly
#  instead. Do not "fix" this by adding a link dependency.
#
#  ⚠ AND THE FAILURE MODE THIS GUARDS IS THE ONE PHASE 0 EXISTS FOR. Under GL 3.3 the whole
#  compute path linked cleanly and did nothing, with no diagnostic (rlComputeShaderDispatch was a
#  silent empty function). So a MISSING SDK here must not degrade quietly: PS2X_HAVE_VULKAN is
#  left undefined, CreateVulkanGsBackend() returns nullptr with a printed reason, and the SPIR-V
#  loader says "this is a build gap, not a runtime one".
if(NOT PS2X_IS_ANDROID AND NOT PLATFORM_VITA)
    set(PS2X_VULKAN_INCLUDE_DIR "")
    if(DEFINED ENV{VULKAN_SDK} AND EXISTS "$ENV{VULKAN_SDK}/Include/vulkan/vulkan.h")
        set(PS2X_VULKAN_INCLUDE_DIR "$ENV{VULKAN_SDK}/Include")
        message(STATUS "ps2x: Vulkan headers from VULKAN_SDK: ${PS2X_VULKAN_INCLUDE_DIR}")
    else()
        find_package(Vulkan QUIET)
        if(Vulkan_FOUND)
            set(PS2X_VULKAN_INCLUDE_DIR "${Vulkan_INCLUDE_DIRS}")
            message(STATUS "ps2x: Vulkan headers from find_package: ${PS2X_VULKAN_INCLUDE_DIR}")
        elseif(EXISTS "${CMAKE_SOURCE_DIR}/third_party/vulkan/include/vulkan/vulkan.h")
            # Last resort: the vendored Khronos headers. Present because the LunarG installer
            # cannot self-elevate from a command line, so the SDK could not be installed in the
            # session that wrote this. Headers alone are enough to BUILD -- the backend loads
            # vulkan-1.dll dynamically -- but NOT enough to VALIDATE: the validation layers ship
            # with the SDK, and PS2X_VKVALIDATE will say so rather than pretend.
            set(PS2X_VULKAN_INCLUDE_DIR "${CMAKE_SOURCE_DIR}/third_party/vulkan/include")
            message(STATUS "ps2x: Vulkan headers VENDORED at ${PS2X_VULKAN_INCLUDE_DIR} "
                           "(no SDK -- validation layers unavailable)")
        endif()
    endif()

    if(PS2X_VULKAN_INCLUDE_DIR STREQUAL "")
        message(WARNING
            "ps2x: NO VULKAN HEADERS FOUND. The Vulkan GS backend will compile to a loud refusal. "
            "Install the Vulkan SDK (it needs an ELEVATED installer -- it cannot self-elevate from "
            "a command line) and re-run cmake.")
    else()
        target_include_directories(ps2_runtime PUBLIC "${PS2X_VULKAN_INCLUDE_DIR}")
        target_compile_definitions(ps2_runtime PUBLIC PS2X_HAVE_VULKAN=1)

        # ---- SPIR-V -------------------------------------------------------------------------
        # The GS kernels are authored once as GLSL and compiled here. Nothing is retyped: the
        # Phase 3+ kernels come from gs_gl_backend.cpp's #version 430 sources with a version bump
        # and explicit set= on their bindings; std430 layout is unchanged.
        # ---- shaderc: GLSL -> SPIR-V AT RUNTIME ---------------------------------------------
        # ⚠ Not a convenience. The GS kernels are BUILT AS STRINGS at runtime and the 82 validation
        # arms prove they are not vacuous by MUTATING that string (ApplyGlMutant,
        # gs_gl_backend.cpp:3859) -- four self-deleting mutants were caught this way. Compiling
        # SPIR-V at build time would make every one of those arms impossible, so the compiler has
        # to be in the process. shaderc_combined is STATIC, so this is a build-time dependency
        # only: the shipped binary still needs no SDK.
        # ⚠ shaderc_SHARED, not shaderc_combined, and the reason is specific and load-bearing:
        # the SDK's static `shaderc_combined.lib` is built with a NEWER MSVC toolset than this
        # project pins (14.34.31933). Linking it fails with 13 unresolved externals -- the STL's
        # vectorized-algorithm helpers `__std_remove_8`, `__std_find_last_trivial_1`,
        # `__std_mismatch_4`, `__std_min_4u/4i`, `__std_max_4u` plus `__imp_exp2`/`__imp_round(f)`
        # -- because those live in a later msvcp140 than 14.34 ships. The toolset is NOT free to
        # move: build_j4.bat and PLAN §6 record that LTCG and /arch:AVX2 already make MSVC 14.34
        # ICE on the recompiled code, so changing compilers is its own project.
        # The shared build carries its own CRT and sidesteps the mismatch entirely; its DLL is
        # copied next to the runner below.
        # ⚠ NEW cache variable name, deliberately. find_library() does NOT re-search when its
        # result variable is already in the cache, so an earlier configure that resolved
        # PS2X_SHADERC to shaderc_combined keeps winning even after the NAMES list changes -- the
        # build then fails at LINK with the 13 STL externals, pointing at a library the current
        # CMakeLists no longer names. This is the same trap GPU_BACKEND_PLAN.md records for
        # OPENGL_VERSION, where a cached OFF survived every reconfigure until FORCE was added.
        find_library(PS2X_SHADERC_SHARED NAMES shaderc_shared
                     HINTS "$ENV{VULKAN_SDK}/Lib" "$ENV{VULKAN_SDK}/lib")
        set(PS2X_SHADERC "${PS2X_SHADERC_SHARED}")
        find_file(PS2X_SHADERC_DLL NAMES shaderc_shared.dll
                  HINTS "$ENV{VULKAN_SDK}/Bin" "$ENV{VULKAN_SDK}/bin")
        if(PS2X_SHADERC)
            target_link_libraries(ps2_runtime PUBLIC "${PS2X_SHADERC}")
            target_compile_definitions(ps2_runtime PUBLIC PS2X_HAVE_SHADERC=1)
            message(STATUS "ps2x: shaderc (runtime GLSL->SPIR-V): ${PS2X_SHADERC}")
            if(PS2X_SHADERC_DLL)
                # Next to the runner, because a missing DLL here is a process that will not start
                # at all -- a failure mode with no diagnostic, which is the one thing this backend
                # is arranged to never have.
                file(COPY "${PS2X_SHADERC_DLL}" DESTINATION "${CMAKE_CURRENT_BINARY_DIR}")
            else()
                message(WARNING "ps2x: shaderc_shared.dll not found next to its import library. "
                                "The runner will fail to START, with no message.")
            endif()
        else()
            message(WARNING
                "ps2x: shaderc_combined not found. The Vulkan backend cannot compile the GS "
                "kernels and will refuse loudly; Phase 0 still runs from prebuilt SPIR-V.")
        endif()

        find_program(PS2X_GLSLC NAMES glslc HINTS "$ENV{VULKAN_SDK}/Bin" "$ENV{VULKAN_SDK}/bin")
        find_program(PS2X_GLSLANG NAMES glslangValidator glslang
                     HINTS "$ENV{VULKAN_SDK}/Bin" "$ENV{VULKAN_SDK}/bin"
                           "${CMAKE_SOURCE_DIR}/third_party/vulkan/bin")

        set(PS2X_VK_SPIRV_DIR "${CMAKE_CURRENT_BINARY_DIR}/spirv")
        file(MAKE_DIRECTORY "${PS2X_VK_SPIRV_DIR}")
        set(PS2X_VK_SHADERS src/lib/gs/shaders/phase0_fill.comp)

        if(PS2X_GLSLC OR PS2X_GLSLANG)
            set(PS2X_SPIRV_OUTPUTS "")
            foreach(shader ${PS2X_VK_SHADERS})
                get_filename_component(shader_name "${shader}" NAME)
                set(spv "${PS2X_VK_SPIRV_DIR}/${shader_name}.spv")
                if(PS2X_GLSLC)
                    set(compile_cmd "${PS2X_GLSLC}" -O
                        "${CMAKE_CURRENT_SOURCE_DIR}/${shader}" -o "${spv}")
                else()
                    set(compile_cmd "${PS2X_GLSLANG}" -V
                        "${CMAKE_CURRENT_SOURCE_DIR}/${shader}" -o "${spv}")
                endif()
                add_custom_command(
                    OUTPUT "${spv}"
                    COMMAND ${compile_cmd}
                    DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/${shader}"
                    COMMENT "SPIR-V: ${shader_name}"
                    VERBATIM)
                list(APPEND PS2X_SPIRV_OUTPUTS "${spv}")
            endforeach()
            add_custom_target(ps2x_vk_shaders ALL DEPENDS ${PS2X_SPIRV_OUTPUTS})
            add_dependencies(ps2_runtime ps2x_vk_shaders)
            target_compile_definitions(ps2_runtime PUBLIC
                PS2X_VK_SPIRV_DIR="${PS2X_VK_SPIRV_DIR}")
            message(STATUS "ps2x: SPIR-V -> ${PS2X_VK_SPIRV_DIR}")
        else()
            # Headers but no compiler: Phase 0a (device + memory round trip, no shader) still
            # runs and still means something. Phase 0b refuses and names this as the reason.
            message(WARNING
                "ps2x: Vulkan headers found but neither glslc nor glslangValidator. Phase 0a will "
                "run; Phase 0b (compute dispatch) will refuse. Both live in %VULKAN_SDK%/Bin.")
        endif()
    endif()
endif()

target_compile_definitions(ps2_runtime PRIVATE
    PS2X_HAS_FFMPEG=$<BOOL:${PS2X_ENABLE_FFMPEG}>
)

file(GLOB_RECURSE KERNEL_SRC_FILES CONFIGURE_DEPENDS
    "${CMAKE_CURRENT_SOURCE_DIR}/src/lib/Kernel/*.cpp"
)

target_sources(ps2_runtime PRIVATE
    ${KERNEL_SRC_FILES}
)

# GAME OVERRIDES.
#
# â›” src/overrides/ was globbed by NOTHING after the upstream merge, which silently dropped
# radiata_overrides.cpp -- 7,493 lines, the largest single piece of local work here -- out of the
# build while leaving it on disk. Nothing warned: game_overrides.cpp's registry still compiled
# and still ran, it was just permanently EMPTY, so every PS2_REGISTER_GAME_OVERRIDE was a no-op
# and 24 of the project's PS2X_* toggles referred to code that was not in the binary.
#
# An uncompiled source file is invisible to every check that matters -- it does not break the
# build, it does not appear in a link map, and grep still finds its code. If you remove this
# block, the only symptom will be behaviour quietly reverting.
file(GLOB OVERRIDE_SRC_FILES CONFIGURE_DEPENDS
    "${CMAKE_CURRENT_SOURCE_DIR}/src/overrides/*.cpp"
)
# âš  ATTACHED TO THE EXECUTABLE, NOT TO ps2_runtime -- and that distinction is the whole point.
#
# PS2_REGISTER_GAME_OVERRIDE declares a static AutoRegister object inside an ANONYMOUS namespace,
# so the translation unit exports no symbol anyone references. Inside a static library that is
# fatal: the linker only pulls in a .lib member that resolves an undefined symbol, so the object
# is discarded and its static initialiser never runs. Measured exactly that -- the file compiled,
# the binary linked, and the run produced ZERO [radiata] registration lines.
#
# Objects listed on an executable target are handed to the linker directly and are always
# included, so the initialiser runs. If this is ever moved back under ps2_runtime it must be
# paired with /WHOLEARCHIVE or an explicit symbol reference, or the overrides silently vanish
# again -- with no build error to show for it.
#
# The target_sources() call itself lives further down, after add_executable(ps2EntryRunner).

file(GLOB RUNNER_SRC_FILES CONFIGURE_DEPENDS
    "${CMAKE_CURRENT_SOURCE_DIR}/src/runner/*.cpp"
)

set(RUNNER_MAIN_CPP "${CMAKE_CURRENT_SOURCE_DIR}/src/runner/main.cpp")
set(ROOT_MAIN_CPP "${CMAKE_CURRENT_SOURCE_DIR}/src/main.cpp")

if(EXISTS "${RUNNER_MAIN_CPP}")
    list(APPEND RUNNER_SRC_FILES "${RUNNER_MAIN_CPP}")
elseif(EXISTS "${ROOT_MAIN_CPP}")
    list(APPEND RUNNER_SRC_FILES "${ROOT_MAIN_CPP}")
endif()

if(PS2X_IS_ANDROID)
    add_library(ps2EntryRunner SHARED
        ${RUNNER_SRC_FILES}
    )

    target_link_options(ps2EntryRunner PRIVATE "-Wl,--undefined=ANativeActivity_onCreate")
else()
    add_executable(ps2EntryRunner
        ${RUNNER_SRC_FILES}
    )
endif()

if(PS2X_ENABLE_RUNNER_UNITY_BUILD)
    set_target_properties(ps2EntryRunner PROPERTIES
        UNITY_BUILD ON
        UNITY_BUILD_BATCH_SIZE "${PS2X_RUNNER_UNITY_BUILD_BATCH_SIZE}"
    )
endif()

if(PS2X_ENABLE_RUNNER_PCH)
    set(PS2X_RUNNER_PCH_HEADERS
        "${CMAKE_CURRENT_SOURCE_DIR}/include/ps2_runtime_macros.h"
        "${CMAKE_CURRENT_SOURCE_DIR}/include/ps2_runtime.h"
    )

    foreach(PS2X_RUNNER_GENERATED_HEADER IN ITEMS
        "${CMAKE_CURRENT_SOURCE_DIR}/include/ps2_recompiled_functions.h"
        "${CMAKE_CURRENT_SOURCE_DIR}/include/ps2_recompiled_stubs.h")
        if(EXISTS "${PS2X_RUNNER_GENERATED_HEADER}")
            list(APPEND PS2X_RUNNER_PCH_HEADERS "${PS2X_RUNNER_GENERATED_HEADER}")
        endif()
    endforeach()

    list(APPEND PS2X_RUNNER_PCH_HEADERS
        "${CMAKE_CURRENT_SOURCE_DIR}/include/ps2_syscalls.h"
        "${CMAKE_CURRENT_SOURCE_DIR}/include/ps2_stubs.h"
    )

    target_precompile_headers(ps2EntryRunner PRIVATE ${PS2X_RUNNER_PCH_HEADERS})
endif()

if(PS2X_DEFAULT_BOOT_ELF_DEFINE)
    target_compile_definitions(ps2EntryRunner PRIVATE
        PS2X_DEFAULT_BOOT_ELF="${PS2X_DEFAULT_BOOT_ELF_DEFINE}"
    )
endif()

if(MSVC)
    target_compile_options(ps2EntryRunner PRIVATE /FS)
endif()

target_include_directories(ps2_runtime PUBLIC
    ${CMAKE_CURRENT_SOURCE_DIR}/include
    ${CMAKE_CURRENT_SOURCE_DIR}/src/lib/Kernel
)

target_link_libraries(ps2_runtime PUBLIC ps2_host_backend ffmpeg ps2_iop)
if(MSVC)
    target_link_options(ps2EntryRunner PRIVATE /MAP)   # names for prof.py
endif()
target_link_libraries(ps2EntryRunner
    PRIVATE
    ps2_runtime
)

# Game overrides -- see the OVERRIDE_SRC_FILES glob above for why these attach to the executable
# and not to ps2_runtime (anonymous-namespace static registrars are discarded from a static lib).
target_sources(ps2EntryRunner PRIVATE
    ${OVERRIDE_SRC_FILES}
)

if(PS2X_ENABLE_DEBUG_UI AND NOT PS2X_IS_VITA AND NOT PS2X_IS_ANDROID)
    target_sources(ps2EntryRunner PRIVATE
        src/lib/ps2_debug_panel.cpp
    )
    target_link_libraries(ps2EntryRunner PRIVATE rlImGui imgui)
    target_compile_definitions(ps2EntryRunner PRIVATE PS2X_ENABLE_DEBUG_UI=1)
endif()

ps2x_stage_ffmpeg_runtime_dlls(ps2EntryRunner)

if(PS2X_IS_VITA)
    set(VITA_MKSFOEX_FLAGS "${VITA_MKSFOEX_FLAGS} -d PARENTAL_LEVEL=1") 
    set(VITA_MKSFOEX_FLAGS "${VITA_MKSFOEX_FLAGS} -d ATTRIBUTE2=12")

    if(PS2X_VITA_CREATE_PACKAGE)
        set(PS2X_VITA_VPK_FILES "")

        foreach(PS2X_VITA_MODULE IN ITEMS
            libgpu_es4_ext.suprx
            libIMGEGL.suprx
            libGLESv2.suprx
            libpvrPSP2_WSEGL.suprx
            libGL.suprx)
            set(PS2X_VITA_MODULE_PATH "${CMAKE_CURRENT_SOURCE_DIR}/vita/module/${PS2X_VITA_MODULE}")

            if(EXISTS "${PS2X_VITA_MODULE_PATH}")
                list(APPEND PS2X_VITA_VPK_FILES FILE "${PS2X_VITA_MODULE_PATH}" "module/${PS2X_VITA_MODULE}")
            else()
                message(WARNING
                    "Missing ${PS2X_VITA_MODULE_PATH}; the vpk will rely on ur0:data/external/ for it")
            endif()
        endforeach()

        vita_create_self(eboot.bin ps2EntryRunner UNSAFE)
        vita_create_vpk(ps2EntryRunner.vpk ${PS2X_VITA_TITLEID} eboot.bin
            VERSION ${PS2X_VITA_VERSION}
            NAME ${PS2X_VITA_APP_NAME}
            ${PS2X_VITA_VPK_FILES}
        )
    endif()
endif()

if(CMAKE_BUILD_TYPE STREQUAL "Release" OR CMAKE_BUILD_TYPE STREQUAL "RelWithDebInfo")
    EnableFastReleaseMode(ps2_runtime)
    EnableFastReleaseMode(ps2EntryRunner)

    if(WIN32 AND NOT PS2X_SHOW_WINDOWS_CONSOLE)
        if(MSVC)
            target_link_options(ps2EntryRunner PRIVATE
                $<$<OR:$<CONFIG:Release>,$<CONFIG:RelWithDebInfo>>:/SUBSYSTEM:WINDOWS>
                $<$<OR:$<CONFIG:Release>,$<CONFIG:RelWithDebInfo>>:/ENTRY:mainCRTStartup>
            )
        elseif(MINGW)
            target_link_options(ps2EntryRunner PRIVATE
                $<$<OR:$<CONFIG:Release>,$<CONFIG:RelWithDebInfo>>:-mwindows>
            )
        endif()
    endif()
endif()

# Work around WinAPI vs raylib symbol clash for CloseWindow on x64
if(MSVC)
    target_link_options(ps2EntryRunner PRIVATE "/FORCE:MULTIPLE")
endif()

# Vita: Work around for GCC 10's LTO plugin
if(PS2X_IS_VITA)
    target_link_options(ps2EntryRunner PRIVATE "-Wl,--allow-multiple-definition")
    target_sources(ps2EntryRunner PRIVATE src/lib/ps2_vita_runtime.cpp)
    set_source_files_properties(src/lib/ps2_vita_runtime.cpp PROPERTIES
        SKIP_UNITY_BUILD_INCLUSION TRUE
        COMPILE_OPTIONS "-fno-lto"
    )
endif()

if(PS2X_IS_ANDROID)
    target_sources(ps2EntryRunner PRIVATE src/lib/ps2_android_runtime.cpp)
endif()

install(TARGETS ps2_runtime ps2EntryRunner
    RUNTIME DESTINATION bin
    LIBRARY DESTINATION lib
    ARCHIVE DESTINATION lib
)

if(WIN32 AND PS2X_ENABLE_FFMPEG)
    install(DIRECTORY "${FFMPEG_BIN_DIR}/"
        DESTINATION bin
        FILES_MATCHING
        PATTERN "*.dll"
    )
endif()

install(DIRECTORY include/
    DESTINATION include
)

# The game expects the exact result of each operation, so the recompiled code may not be reordered by /fp:fast.
# This comes last: the last /fp option on the command line counts.
if (MSVC)
    target_compile_options(ps2EntryRunner PRIVATE /fp:precise)
endif()
