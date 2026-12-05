#!/bin/sh
# Golden Sun (The Broken Seal) on the AYN Thor: Golden Sun Recompiled (github.com/Shmargus/GSRecomp, branch asgard-thor,
# asgard/build-thor.sh), the GBA game statically recompiled to aarch64 from the player's own ROM (USA/Europe).
# Saves and savestates stay in this folder's user/; the run-time cache in recomp_cache/.
D="$(dirname "$(readlink -f "$0")")"
ROM="${GS_ROM:-/storage/roms/gba/0171 - Golden Sun (U)(Mode7).gba}"
[ -f "$ROM" ] || { echo "golden-sun: no ROM at $ROM (set GS_ROM)" >&2; exit 1; }
mkdir -p "$D/user" "$D/recomp_cache"
cd "$D" || exit 1
# The engine's default pad layout is positional (GBA A = the bottom face button, B = the right one); the Thor prints A
# on the right and B at the bottom, and Asgard plays by the printed letters (GAME-11). First start only: rebinding in
# the game (F1 > Controls) writes this file and is kept.
[ -f user/keybinds.ini ] || printf '%s\n' '; Asgard: the Thor'"'"'s printed A and B (SDL: b = right, a = bottom)' \
  '[player1_pad]' 'a=b' 'b=a' >user/keybinds.ini
# What upstream's launcher sets for a player build; no run-time compiler on the Thor, so code first built in RAM runs
# through the engine's interpreter (GBARECOMP_SELFHEAL_RECOMPILE=0 stops it looking for one).
export GBARECOMP_PRESENT_IN_PLACE=0 GBARECOMP_AUDIO_STEREO=1 GBARECOMP_EXPERIMENTAL_FIXES=1 GSR_HOST_EFFECTS=1 \
  GSR_GPU_FIELD=1 GSR_GPU_FIELD_ONLY=1 GSR_FRAME_REWIND=1 GSR_SCREEN_FILTERS=1 GSR_UNPACKER_CATCH=1 \
  GBARECOMP_SELFHEAL_RAM=1 GBARECOMP_HEAL_CACHE="$D/recomp_cache" GBARECOMP_SELFHEAL_RECOMPILE=0
# The engine opens the first controller only. On the Thor that is the built-in pad's raw device, which InputPlumber
# takes over and re-exposes as a virtual DualSense: skip the raw one so the engine opens the DualSense.
export SDL_GAMECONTROLLER_IGNORE_DEVICES="${SDL_GAMECONTROLLER_IGNORE_DEVICES:+$SDL_GAMECONTROLLER_IGNORE_DEVICES,}0x2020/0x3001"
# SDL2 drops pad input while none of its windows has keyboard focus; under Wayland it follows one seat, and on the
# Thor that can be sway's seat1 (the bottom touch screen's, no keyboard), so the game never gets focus. Read the pad
# regardless.
export SDL_JOYSTICK_ALLOW_BACKGROUND_EVENTS=1
exec ./GoldenSunRecomp --rom "$ROM" --save "$D/user/golden_sun.sav" --user-directory "$D/user" --fullscreen "$@"
