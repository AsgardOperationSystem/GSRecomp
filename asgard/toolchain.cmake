# Cross build for Asgard OS (AYN Thor, aarch64 glibc) with Asgard's own GCC and sysroot.
# GCC, not clang: the generated game code relies on GCC 15+'s guaranteed tail transfers
# (engine/src/armv4t/runtime_arm_types.h, GBARECOMP_TAIL_TRANSFER). Asgard's GCC is 16.
set(ASGARD_TOOLCHAIN "$ENV{ASGARD_TOOLCHAIN}")
if(NOT ASGARD_TOOLCHAIN)
    set(ASGARD_TOOLCHAIN "/work/build/AsgardOS-SM8550.aarch64/toolchain")
endif()
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR aarch64)
set(CMAKE_SYSROOT "${ASGARD_TOOLCHAIN}/aarch64-asgardos-linux-gnu/sysroot")
# The -16.2.0 drivers directly: the plain names are ccache wrappers, and the
# generated game code (hundreds of MB) would only fill the Asgard ccache.
file(GLOB _asgard_gcc "${ASGARD_TOOLCHAIN}/bin/aarch64-asgardos-linux-gnu-gcc-[0-9]*")
file(GLOB _asgard_gxx "${ASGARD_TOOLCHAIN}/bin/aarch64-asgardos-linux-gnu-g++-[0-9]*")
set(CMAKE_C_COMPILER "${_asgard_gcc}")
set(CMAKE_CXX_COMPILER "${_asgard_gxx}")
set(CMAKE_AR "${ASGARD_TOOLCHAIN}/bin/aarch64-asgardos-linux-gnu-gcc-ar" CACHE FILEPATH "")
set(CMAKE_RANLIB "${ASGARD_TOOLCHAIN}/bin/aarch64-asgardos-linux-gnu-gcc-ranlib" CACHE FILEPATH "")
set(CMAKE_OBJCOPY "${ASGARD_TOOLCHAIN}/bin/aarch64-asgardos-linux-gnu-objcopy" CACHE FILEPATH "")
set(CMAKE_STRIP "${ASGARD_TOOLCHAIN}/bin/aarch64-asgardos-linux-gnu-strip" CACHE FILEPATH "")
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
