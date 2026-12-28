set(OPENWL_SWIFT_SOURCES
    "${CMAKE_CURRENT_SOURCE_DIR}/macos-swift/Handles.swift"
    "${CMAKE_CURRENT_SOURCE_DIR}/macos-swift/KeyMap.swift"
    "${CMAKE_CURRENT_SOURCE_DIR}/macos-swift/AppDelegate.swift"
    "${CMAKE_CURRENT_SOURCE_DIR}/macos-swift/Window.swift"
    "${CMAKE_CURRENT_SOURCE_DIR}/macos-swift/ContentView.swift"
    "${CMAKE_CURRENT_SOURCE_DIR}/macos-swift/MenuAndActions.swift"
    "${CMAKE_CURRENT_SOURCE_DIR}/macos-swift/DragDropClipboard.swift"
    "${CMAKE_CURRENT_SOURCE_DIR}/macos-swift/DialogsAndTimers.swift"
    "${CMAKE_CURRENT_SOURCE_DIR}/macos-swift/OpenWLAPI.swift"
)

set(CMAKE_OSX_DEPLOYMENT_TARGET "15.0" CACHE STRING "Minimum macOS version")
if(CMAKE_OSX_DEPLOYMENT_TARGET)
    set(_OPENWL_DEPLOY_TARGET "${CMAKE_OSX_DEPLOYMENT_TARGET}")
else()
    set(_OPENWL_DEPLOY_TARGET "15.0")
endif()

# Locate swiftc via xcrun (falls back to PATH)
execute_process(
    COMMAND xcrun --find swiftc
    OUTPUT_VARIABLE OPENWL_SWIFTC
    OUTPUT_STRIP_TRAILING_WHITESPACE
    ERROR_QUIET
)
if(NOT OPENWL_SWIFTC)
    find_program(OPENWL_SWIFTC swiftc REQUIRED)
endif()

# Resolve macOS SDK path
if(CMAKE_OSX_SYSROOT AND EXISTS "${CMAKE_OSX_SYSROOT}")
    set(_OPENWL_SDK "${CMAKE_OSX_SYSROOT}")
else()
    execute_process(
        COMMAND xcrun --show-sdk-path
        OUTPUT_VARIABLE _OPENWL_SDK
        OUTPUT_STRIP_TRAILING_WHITESPACE
        ERROR_QUIET
    )
endif()

# Determine target architecture(s)
if(CMAKE_OSX_ARCHITECTURES)
    set(_OPENWL_ARCHS ${CMAKE_OSX_ARCHITECTURES})
else()
    set(_OPENWL_ARCHS "${CMAKE_SYSTEM_PROCESSOR}")
endif()
list(GET _OPENWL_ARCHS 0 _OPENWL_PRIMARY_ARCH)

# Query Swift runtime library search paths from the active toolchain
set(_OPENWL_SWIFT_LIB_DIRS "")
if(_OPENWL_SDK AND EXISTS "${_OPENWL_SDK}/usr/lib/swift")
    list(APPEND _OPENWL_SWIFT_LIB_DIRS "${_OPENWL_SDK}/usr/lib/swift")
endif()
execute_process(
    COMMAND "${OPENWL_SWIFTC}" -print-target-info -target "${_OPENWL_PRIMARY_ARCH}-apple-macosx${_OPENWL_DEPLOY_TARGET}"
    OUTPUT_VARIABLE _OPENWL_SWIFT_TARGET_INFO
    RESULT_VARIABLE _OPENWL_SWIFT_INFO_RES
    ERROR_QUIET
)
if(_OPENWL_SWIFT_INFO_RES EQUAL 0 AND _OPENWL_SWIFT_TARGET_INFO)
    string(JSON _OPENWL_RUNTIME_PATHS_LEN LENGTH "${_OPENWL_SWIFT_TARGET_INFO}" "paths" "runtimeLibraryPaths")
    if(_OPENWL_RUNTIME_PATHS_LEN GREATER 0)
        math(EXPR _OPENWL_LAST_IDX "${_OPENWL_RUNTIME_PATHS_LEN} - 1")
        foreach(_idx RANGE 0 ${_OPENWL_LAST_IDX})
            string(JSON _rt_dir GET "${_OPENWL_SWIFT_TARGET_INFO}" "paths" "runtimeLibraryPaths" ${_idx})
            if(EXISTS "${_rt_dir}")
                list(APPEND _OPENWL_SWIFT_LIB_DIRS "${_rt_dir}")
            endif()
        endforeach()
    endif()
endif()
list(REMOVE_DUPLICATES _OPENWL_SWIFT_LIB_DIRS)

set(_OPENWL_SWIFT_TMP "${CMAKE_CURRENT_BINARY_DIR}/SwiftTmp")
set(_OPENWL_SWIFT_CACHE "${CMAKE_CURRENT_BINARY_DIR}/SwiftModuleCache")
file(MAKE_DIRECTORY "${_OPENWL_SWIFT_TMP}" "${_OPENWL_SWIFT_CACHE}")

set(_OPENWL_COMMON_SWIFT_FLAGS
    -module-cache-path "${_OPENWL_SWIFT_CACHE}"
    -swift-version 6
    -cxx-interoperability-mode=default
    -parse-as-library
    -wmo
    -module-name OpenWL
    $<IF:$<CONFIG:Debug>,-Onone,-O>
    $<$<CONFIG:Debug>:-g>
    -import-objc-header "${CMAKE_CURRENT_SOURCE_DIR}/openwl.h"
)
if(_OPENWL_SDK)
    list(PREPEND _OPENWL_COMMON_SWIFT_FLAGS -sdk "${_OPENWL_SDK}")
endif()

list(LENGTH _OPENWL_ARCHS _OPENWL_NUM_ARCHS)
set(_OPENWL_SWIFT_OBJ "${CMAKE_CURRENT_BINARY_DIR}/OpenWLSwift.o")

if(_OPENWL_NUM_ARCHS EQUAL 1)
    add_custom_command(
        OUTPUT "${_OPENWL_SWIFT_OBJ}"
        COMMAND "${CMAKE_COMMAND}" -E env "TMPDIR=${_OPENWL_SWIFT_TMP}"
            "${OPENWL_SWIFTC}"
            -target "${_OPENWL_PRIMARY_ARCH}-apple-macosx${_OPENWL_DEPLOY_TARGET}"
            ${_OPENWL_COMMON_SWIFT_FLAGS}
            -emit-object -o "${_OPENWL_SWIFT_OBJ}"
            ${OPENWL_SWIFT_SOURCES}
        DEPENDS ${OPENWL_SWIFT_SOURCES} "${CMAKE_CURRENT_SOURCE_DIR}/openwl.h"
        COMMENT "Compiling OpenWL Swift 6 module (${_OPENWL_PRIMARY_ARCH}, macOS ${_OPENWL_DEPLOY_TARGET}+)"
        VERBATIM
    )
else()
    set(_OPENWL_ARCH_OBJS "")
    foreach(_arch IN LISTS _OPENWL_ARCHS)
        set(_arch_obj "${CMAKE_CURRENT_BINARY_DIR}/OpenWLSwift_${_arch}.o")
        list(APPEND _OPENWL_ARCH_OBJS "${_arch_obj}")
        add_custom_command(
            OUTPUT "${_arch_obj}"
            COMMAND "${CMAKE_COMMAND}" -E env "TMPDIR=${_OPENWL_SWIFT_TMP}"
                "${OPENWL_SWIFTC}"
                -target "${_arch}-apple-macosx${_OPENWL_DEPLOY_TARGET}"
                ${_OPENWL_COMMON_SWIFT_FLAGS}
                -emit-object -o "${_arch_obj}"
                ${OPENWL_SWIFT_SOURCES}
            DEPENDS ${OPENWL_SWIFT_SOURCES} "${CMAKE_CURRENT_SOURCE_DIR}/openwl.h"
            COMMENT "Compiling OpenWL Swift 6 module (${_arch}, macOS ${_OPENWL_DEPLOY_TARGET}+)"
            VERBATIM
        )
    endforeach()
    add_custom_command(
        OUTPUT "${_OPENWL_SWIFT_OBJ}"
        COMMAND lipo -create ${_OPENWL_ARCH_OBJS} -output "${_OPENWL_SWIFT_OBJ}"
        DEPENDS ${_OPENWL_ARCH_OBJS}
        COMMENT "Creating universal OpenWL Swift object"
        VERBATIM
    )
endif()

# Expose Swift sources to IDE project navigators while building via custom command
set_source_files_properties(${OPENWL_SWIFT_SOURCES} PROPERTIES HEADER_FILE_ONLY TRUE)
set_source_files_properties("${_OPENWL_SWIFT_OBJ}" PROPERTIES EXTERNAL_OBJECT TRUE GENERATED TRUE)

add_library(OpenWL SHARED
    macos-swift/c_exports.cpp
    "${_OPENWL_SWIFT_OBJ}"
    ${OPENWL_SWIFT_SOURCES}
)

set_target_properties(OpenWL PROPERTIES
    C_VISIBILITY_PRESET hidden
    CXX_VISIBILITY_PRESET hidden
    VISIBILITY_INLINED_HIDDEN YES
    FRAMEWORK TRUE
    MACOSX_FRAMEWORK_IDENTIFIER "org.whatever.OpenWL"
    MACOSX_RPATH TRUE
    PUBLIC_HEADER "openwl.h"
)

target_include_directories(OpenWL
    PUBLIC
        $<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}>
        $<INSTALL_INTERFACE:Headers>
)

target_link_directories(OpenWL PRIVATE ${_OPENWL_SWIFT_LIB_DIRS})

find_library(AppKit_framework AppKit REQUIRED)
find_library(Foundation_framework Foundation REQUIRED)
find_library(UniformTypeIdentifiers_framework UniformTypeIdentifiers REQUIRED)
target_link_libraries(OpenWL PRIVATE
    ${AppKit_framework}
    ${Foundation_framework}
    ${UniformTypeIdentifiers_framework}
)
