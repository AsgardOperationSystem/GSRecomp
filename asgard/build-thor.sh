#!/bin/sh
# Golden Sun Recompiled for Asgard OS on the AYN Thor (Linux aarch64, glibc).
#
# Upstream builds the game code on the player's machine from their ROM (player_builder/).
# Here the same pieces run on this x86 host instead, inside Asgard's pinned build container:
#   1. host tools, built with the container's gcc: engine/tools/gba_recompile (the translator)
#      and player_builder/ as gsr_builder and tla_builder;
#   2. the builder translates the ROM into C++ (--generate-only), then scripts/block_timing.py
#      writes the block-timing copy, as scripts/build_game.ps1 and make_release_linux.sh do;
#   3. each game's CMake tree is cross-compiled with Asgard's GCC 16 and sysroot
#      (asgard/toolchain.cmake): the engine program plus the game library built from the ROM,
#      which upstream's Linux split build (GSR_SPLIT_GAME_CODE / TLA_SPLIT_GAME_CODE) links
#      side by side with $ORIGIN as the run path.
# No PowerShell is needed. Generated code (derived from the ROM) stays in build-host/; the
# binaries go to build-thor/<game>/. Neither is committed (.git/info/exclude).
#
#   GS_ROM=/path/gs1.gba [TLA_ROM=/path/tla.gba] [ASGARD=~/projects/asgardos/asgardos] \
#     [JOBS=3] asgard/build-thor.sh [tbs] [tla]
#
# JOBS bounds the compile jobs: one generated file takes 0.65 to 1.3 GB at -Og (upstream's
# measurement), so keep JOBS * 1.3 GB under the free memory. Default: both games whose ROM
# is given. GSR_ANY_ROM=1 lets a ROM through whose SHA-1 is not a supported revision (the code
# is then translated with the USA/Europe configuration and may not work).
set -eu
HERE="$(cd "$(dirname "$0")/.." && pwd)"
ASGARD="${ASGARD:-$HERE/../asgardos}"
ASGARD="$(cd "$ASGARD" && pwd)"
IMAGE=$(sed -n 's/^docker-%: DOCKER_IMAGE := "\(.*\)"/\1/p' "$ASGARD/Makefile")
[ -n "$IMAGE" ] || { echo "No build image in $ASGARD/Makefile" >&2; exit 1; }
[ -x "$ASGARD/build/AsgardOS-SM8550.aarch64/toolchain/bin/aarch64-asgardos-linux-gnu-gcc" ] ||
    { echo "No Asgard toolchain in $ASGARD/build (run ./build.sh there first)" >&2; exit 1; }
GAMES="${*:-}"
if [ -z "$GAMES" ]; then
    [ -n "${GS_ROM:-}" ] && GAMES="tbs"
    [ -n "${TLA_ROM:-}" ] && GAMES="$GAMES tla"
fi
[ -n "$GAMES" ] || { echo "Give GS_ROM and/or TLA_ROM." >&2; exit 2; }
ROMS=$(mktemp -d)
trap 'rm -rf "$ROMS"' EXIT
for g in $GAMES; do
    case $g in
        tbs) [ -f "${GS_ROM:-}" ] || { echo "GS_ROM is not a file" >&2; exit 2; }
             ln "$GS_ROM" "$ROMS/tbs.gba" 2>/dev/null || cp "$GS_ROM" "$ROMS/tbs.gba" ;;
        tla) [ -f "${TLA_ROM:-}" ] || { echo "TLA_ROM is not a file" >&2; exit 2; }
             ln "$TLA_ROM" "$ROMS/tla.gba" 2>/dev/null || cp "$TLA_ROM" "$ROMS/tla.gba" ;;
        *) echo "Unknown game $g (tbs, tla)" >&2; exit 2 ;;
    esac
done

exec docker run --rm -u "$(id -u):$(id -g)" -e HOME=/tmp -e GAMES="$GAMES" -e JOBS="${JOBS:-3}" \
    -e GSR_ANY_ROM="${GSR_ANY_ROM:-}" \
    -v "$ASGARD:/work" -v "$HERE:/port" -v "$ROMS:/roms:ro" -w /port "$IMAGE" sh -euc '
T=/work/build/AsgardOS-SM8550.aarch64/toolchain
CMAKE=$T/bin/cmake NINJA=$T/bin/ninja
H=/port/build-host

# ---- 1. Host tools (x86, run only here) ------------------------------------------------
$CMAKE -S engine -B $H/tools -G Ninja -DCMAKE_MAKE_PROGRAM=$NINJA -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_C_COMPILER=/usr/bin/gcc -DCMAKE_CXX_COMPILER=/usr/bin/g++ -DGBARECOMP_LINK_BIOS=OFF >/dev/null
$CMAKE --build $H/tools --target gba_recompile -j"$JOBS"
B=player_builder E=engine/src
for v in gsr: tla:-DGSR_BUILDER_TLA=1; do
    n=${v%%:*} d=${v#*:}
    out=$H/tools/${n}_builder
    if [ ! -x $out ] || [ -n "$(find player_builder engine/src/armv4t engine/src/gba launcher/build_resources.h -newer $out -print -quit)" ]; then
        echo "Building $out"
        g++ -std=c++20 -O2 $d -w -I$E/armv4t -I$E/gba -o $out $B/builder_main.cpp $B/guest_call.cpp \
            $B/block_timing.cpp $E/armv4t/interpreter.cpp $E/armv4t/arm_decode.cpp \
            $E/armv4t/thumb_decode.cpp $E/armv4t/arm_ir.cpp $E/gba/sha1.cpp -lpthread
    fi
done

# ---- 2/3. Per game: translate the ROM, block timing, cross-compile -----------------------
# generate <builder> <data dir> <rom> <corpus name> <block-timing parts>
generate() {
    work=$H/$4-work
    if [ ! -f $H/$4/.generated-from ] || [ "$(cat $H/$4/.generated-from)" != "$(sha1sum < $3) $(sha1sum < $H/tools/gba_recompile)" ]; then
        echo "Translating $3 into $H/$4"
        rm -rf $work $H/$4
        $H/tools/$1 --generate-only --keep-work --rom $3 --data "$2" --work $work \
            --recompiler $H/tools/gba_recompile --jobs "$JOBS" > $H/$4-generate.log 2>&1 || true
        grep -E "^@(error|done)" $H/$4-generate.log || true
        grep -qx "@done" $H/$4-generate.log || { echo "Translation failed: $work/build-log.txt" >&2; exit 1; }
        mv $work/gen $H/$4
        rm -rf $work
        echo "$(sha1sum < $3) $(sha1sum < $H/tools/gba_recompile)" > $H/$4/.generated-from
    fi
    for part in $5; do
        [ "$part" = . ] && part=
        python3 scripts/block_timing.py $H/$4$part $H/$4_block$part
    done
}
cross() {
    src=$1 bld=$2; shift 2
    $CMAKE -S "$src" -B "$bld" -G Ninja -DCMAKE_MAKE_PROGRAM=$NINJA -DCMAKE_TOOLCHAIN_FILE=/port/asgard/toolchain.cmake \
        -DGBARECOMP_ROOT=/port/engine -DCMAKE_BUILD_TYPE=Release \
        "-DCMAKE_CXX_FLAGS_RELEASE=-O2 -DNDEBUG" "-DCMAKE_C_FLAGS_RELEASE=-O2 -DNDEBUG" \
        -DGSR_RELEASE_VERSION=asgard-thor -DGSR_LINUX_DEV_LAUNCHER=OFF "$@" >/dev/null
}
for g in $GAMES; do
case $g in
tbs)
    generate gsr_builder "The Broken Seal/config/usa" /roms/tbs.gba gs011 .
    C=$H/gs011_block
    cross "The Broken Seal" /port/build-thor/tbs-build -DGSR_BUILD_LOCAL_RUNNER=ON -DGSR_SPLIT_GAME_CODE=ON \
        -DGSR_GAME_CODE_OPT=-Og -DGSR_ENABLE_LTO=ON -DGSR_LTO_JOBS="$JOBS" -DGSR_DEBUG_SYMBOLS=OFF \
        -DGSR_GAME_ROM_SHA1=$(sha1sum < /roms/tbs.gba | cut -c1-40) \
        -DGSR_GAME_CODE_ROOT=$C -DGSR_GENERATED_DIR=$C/main
    $CMAKE --build build-thor/tbs-build --target GoldenSunRecomp GoldenSunGame -j"$JOBS"
    mkdir -p build-thor/tbs
    $T/bin/aarch64-asgardos-linux-gnu-strip -o build-thor/tbs/GoldenSunRecomp build-thor/tbs-build/GoldenSunRecomp
    $T/bin/aarch64-asgardos-linux-gnu-strip -o build-thor/tbs/libGoldenSunGame.so build-thor/tbs-build/libGoldenSunGame.so
    ;;
tla)
    generate tla_builder "The Lost Age/config/tla" /roms/tla.gba tla "/main /reloc"
    C=$H/tla_block
    cross "The Lost Age" /port/build-thor/tla-build -DTLA_SPLIT_GAME_CODE=ON -DTLA_GAME_CODE_OPT=-Og \
        -DTLA_ENABLE_LTO=ON -DTLA_LTO_JOBS="$JOBS" -DTLA_GAME_CODE_COMPILE_JOBS="$JOBS" \
        -DTLA_GAME_ROM_SHA1=$(sha1sum < /roms/tla.gba | cut -c1-40) -DTLA_GENERATED_DIR=$C/main
    $CMAKE --build build-thor/tla-build --target TLARecomp TLAGame -j"$JOBS"
    mkdir -p build-thor/tla
    $T/bin/aarch64-asgardos-linux-gnu-strip -o build-thor/tla/TLARecomp build-thor/tla-build/TLARecomp
    $T/bin/aarch64-asgardos-linux-gnu-strip -o build-thor/tla/libTLAGame.so build-thor/tla-build/libTLAGame.so
    ;;
esac
done
ls -la build-thor/tbs build-thor/tla 2>/dev/null || true
'
