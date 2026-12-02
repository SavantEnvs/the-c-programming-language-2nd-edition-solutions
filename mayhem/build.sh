#!/usr/bin/env bash
#
# mayhem/build.sh — build every fuzz target and the oracle programs. Idempotent, needs no network.
#
# The repo is ~100 independent single-file K&R exercise programs (each has its own main(), reads
# stdin and sometimes argv; upstream's Makefile is just `cc -Wall x.c -o x -lm` per file).
# mayhem/targets.txt lists the programs we fuzz. For each:
#   fuzz build   mayhem/out/<target>   afl-clang-fast + $SANITIZER_FLAGS + $DEBUG_FLAGS; the
#                exercise's own source compiled with -Dmain=prog_main and linked with the
#                whole-program driver mayhem/stdin_argv_main.c (input file -> argv + stdin).
#   oracle build mayhem/out/plain/<target>   the unmodified program, normal flags (cc -O2 ... -lm),
#                run by mayhem/test.sh against known inputs.
# Binaries have no extension, so upstream's .gitignore ("ignore all files without an extension")
# covers everything this writes; `git clean -ffdX` removes it all.
set -euo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH

: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}"
: "${MAYHEM_JOBS:=$(nproc)}"
: "${COVERAGE_FLAGS=}"
: "${SRC:=/mayhem}"
export SANITIZER_FLAGS DEBUG_FLAGS CC MAYHEM_JOBS COVERAGE_FLAGS

# UBSan's -fsanitize=function halts on the K&R idiom of calling a comparator through a cast
# function pointer (e.g. sort.c's `(int (*)(void *, void *))comp` handed to quick_sort), i.e. on
# every multi-line input of the sort programs. Relax only that check; ASan and the rest of UBSan
# stay halting. (Appended only when UBSan is on, so the empty no-sanitizer build stays empty.)
FUZZ_SAN="$SANITIZER_FLAGS"
case "$FUZZ_SAN" in *undefined*) FUZZ_SAN="$FUZZ_SAN -fno-sanitize=function" ;; esac

# AFL instrumentation (Mayhemfile `afl: true`): afl-clang-fast wraps clang, found by name on PATH.
FUZZ_CC=afl-clang-fast
export AFL_QUIET=1

cd "$SRC"
OUT="$SRC/mayhem/out"
mkdir -p "$OUT/obj" "$OUT/plain"

$FUZZ_CC $FUZZ_SAN $DEBUG_FLAGS -c mayhem/lsan_off.c -o "$OUT/obj/lsan_off.o"

build_one() {
    local name="$1" src="$2" mode="$3" defs
    shift 3
    # optional 4th+ columns: extra driver -D knobs (input framing, see stdin_argv_main.c)
    local extra="$*"
    case "$mode" in
        0) defs="-DINPUT_ARGV=0" ;;
        1) defs="-DINPUT_ARGV=1" ;;
        nofiles) defs="-DINPUT_ARGV=1 -DARGV_NO_FILES=1" ;;
        *) echo "bad mode '$mode' for $name" >&2; return 1 ;;
    esac
    local ldextra=""
    case "$extra" in *-DZERO_MALLOC=1*) ldextra="-Wl,--wrap=malloc" ;; esac
    # --entry=<file>: <file> provides prog_main() instead of the exercise's own main(), which is
    # renamed out of the way (minscanf.c: its main() hard-codes every format, see
    # mayhem/minscanf_dispatch.c). The exercise's other functions are fuzzed unchanged.
    local entry="" entry_obj="" rename="-Dmain=prog_main" kn knobs=""
    for kn in $extra; do
        case "$kn" in
            --entry=*) entry="${kn#--entry=}" ;;
            *) knobs="$knobs $kn" ;;
        esac
    done
    if [ -n "$entry" ]; then
        rename="-Dmain=${name}_fixed_main"
        entry_obj="$OUT/obj/$name.entry.o"
        $FUZZ_CC $FUZZ_SAN $DEBUG_FLAGS -c "$entry" -o "$entry_obj"
    fi
    # -w: these are textbook programs; their warnings are not ours to fix.
    $FUZZ_CC $FUZZ_SAN $DEBUG_FLAGS -w $rename -c "$src" -o "$OUT/obj/$name.prog.o"
    $FUZZ_CC $FUZZ_SAN $DEBUG_FLAGS $defs $knobs -c mayhem/stdin_argv_main.c -o "$OUT/obj/$name.main.o"
    $FUZZ_CC $FUZZ_SAN $DEBUG_FLAGS "$OUT/obj/$name.main.o" $entry_obj "$OUT/obj/$name.prog.o" \
        "$OUT/obj/lsan_off.o" $ldextra -lm -o "$OUT/$name"
    # oracle: the unmodified program with normal flags
    $CC -O2 -w $COVERAGE_FLAGS "$src" -o "$OUT/plain/$name" -lm
}
export -f build_one
export OUT FUZZ_SAN FUZZ_CC

grep -v '^#' mayhem/targets.txt | grep . | \
    xargs -P "$MAYHEM_JOBS" -L 1 bash -c 'build_one "$@"' _

# every target must exist
for name in $(grep -v '^#' mayhem/targets.txt | awk 'NF {print $1}'); do
    [ -x "$OUT/$name" ] && [ -x "$OUT/plain/$name" ] || { echo "missing binary for $name" >&2; exit 1; }
done
echo "built $(grep -v '^#' mayhem/targets.txt | grep -c .) targets"
