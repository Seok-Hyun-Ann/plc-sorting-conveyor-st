#!/usr/bin/env bash
# run_tests.sh - build the ST program with MATIEC (iec2c -> C -> gcc) and run
# every ST test: scenario tests test/test_*.st, then function block unit tests
# test/unit_*.st. Same script locally (WSL/Linux) and in CI.
#
#   bash scripts/run_tests.sh
#
# Environment:
#   MATIEC_HOME  where matiec is cloned/built (default: ~/.cache/matiec)
#   BUILD_DIR    build output (default: <repo>/build)
#
# Exit code: 0 if every step PASSes, 1 otherwise.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MATIEC_REPO="https://github.com/beremiz/matiec.git"
MATIEC_COMMIT="dd35fae5004b5c678a8e31d0afe96fd504f7166b"
MATIEC_HOME="${MATIEC_HOME:-$HOME/.cache/matiec}"
BUILD_DIR="${BUILD_DIR:-$ROOT/build}"
RESULTS="$BUILD_DIR/test_results.txt"
CFLAGS="-std=gnu99 -O1 -Wall -Wno-unused"

log() { printf '%s\n' "$*" | tee -a "$RESULTS"; }

# ---------------------------------------------------------------- matiec
matiec_ok() {
    [ -x "$MATIEC_HOME/iec2c" ] && [ -d "$MATIEC_HOME/lib/C" ] &&
        [ "$(git -C "$MATIEC_HOME" rev-parse HEAD 2>/dev/null)" = "$MATIEC_COMMIT" ]
}

ensure_matiec() {
    if matiec_ok; then
        echo "matiec: cached at $MATIEC_HOME (${MATIEC_COMMIT:0:7})"
        return 0
    fi
    echo "matiec: building ${MATIEC_COMMIT:0:7} in $MATIEC_HOME"
    for tool in git flex bison autoreconf make g++ gcc; do
        command -v "$tool" >/dev/null || { echo "ERROR: '$tool' not found (need: git flex bison autoconf automake build-essential)"; return 1; }
    done
    if [ -d "$MATIEC_HOME" ] && [ ! -d "$MATIEC_HOME/.git" ]; then
        echo "ERROR: $MATIEC_HOME exists but is not a matiec git checkout; remove it or set MATIEC_HOME"
        return 1
    fi
    mkdir -p "$MATIEC_HOME"
    (
        set -e
        cd "$MATIEC_HOME"
        [ -d .git ] || git init -q
        git remote get-url origin >/dev/null 2>&1 || git remote add origin "$MATIEC_REPO"
        git fetch -q --depth 1 origin "$MATIEC_COMMIT"
        git checkout -q --force FETCH_HEAD
        git clean -qfdx
        autoreconf -i >/dev/null 2>&1
        ./configure >/dev/null
        make -j"$(nproc 2>/dev/null || echo 2)" >/dev/null 2>&1 || make
    ) > "$BUILD_DIR/matiec_build.log" 2>&1 || {
        echo "ERROR: matiec build failed, see $BUILD_DIR/matiec_build.log"
        tail -30 "$BUILD_DIR/matiec_build.log"
        return 1
    }
    matiec_ok || { echo "ERROR: matiec build finished but iec2c/commit check failed"; return 1; }
    echo "matiec: built OK"
}

# ---------------------------------------------------------------- helpers
# Append an ST file to the combined source: strip UTF-8 BOM and CR, force a final newline.
append_st() {
    printf '(* ---- %s ---- *)\n' "${1#$ROOT/}" >> "$2"
    # line map for error messages: <first line in combined file> <original path>
    printf '%s %s\n' "$(( $(wc -l < "$2") + 1 ))" "${1#$ROOT/}" >> "$2.map"
    sed -e '1s/^\xEF\xBB\xBF//' -e 's/\r$//' "$1" >> "$2"
    printf '\n' >> "$2"
}

# Rewrite "<combined>.st:N:" in iec2c messages to "<original file>:M:".
map_errors() {
    local st="$1"
    awk -v st="$st" '
        NR == FNR { start[++n] = $1; file[n] = $2; next }
        {
            prefix = st ":"
            if (index($0, prefix) == 1) {
                rest = substr($0, length(prefix) + 1)
                ln = rest + 0
                k = 0
                for (i = 1; i <= n; i++) if (start[i] <= ln) k = i
                if (k > 0) {
                    sub(/^[0-9]+/, "", rest)
                    print file[k] ":" (ln - start[k] + 1) rest " (combined line " ln ")"
                    next
                }
            }
            print
        }' "$st.map" -
}

has_configuration() { sed 's/\r$//' "$1" | grep -qiE '^[[:space:]]*CONFIGURATION[[:space:]]'; }

# compile <name> <dir> <combined.st> [extra gcc flags...]
# iec2c -> gcc. Writes <dir>/compile.log. Returns non-zero on error.
compile_st() {
    local name="$1" dir="$2" st="$3"; shift 3
    local out="$dir/c"
    rm -rf "$out"; mkdir -p "$out"
    if ! "$MATIEC_HOME/iec2c" -I "$MATIEC_HOME/lib" -T "$out" "$st" > "$dir/compile.log" 2>&1; then
        echo "iec2c failed ($name):"; map_errors "$st" < "$dir/compile.log" | sed 's/^/    /'
        return 1
    fi
    # Generated files: POUS.c is #included by the resource file, so compile the rest.
    local cfiles=()
    local f
    for f in "$out"/*.c; do
        [ "$(basename "$f")" = "POUS.c" ] || cfiles+=("$f")
    done
    if ! gcc $CFLAGS "$@" -I "$out" -I "$MATIEC_HOME/lib/C" -o "$dir/run" \
            "$ROOT/test/harness/main.c" "${cfiles[@]}" -lm >> "$dir/compile.log" 2>&1; then
        echo "gcc failed ($name):"; sed 's/^/    /' "$dir/compile.log"
        return 1
    fi
    return 0
}

# ---------------------------------------------------------------- main
mkdir -p "$BUILD_DIR"
: > "$RESULTS"
ensure_matiec || exit 1

shopt -s nullglob
# sorted_glob <pattern...>: matching paths, one per line, byte-order sorted.
sorted_glob() { [ $# -gt 0 ] && printf '%s\n' "$@" | LC_ALL=C sort; }
src_files=()
src_config=()
mapfile -t all_src < <(sorted_glob "$ROOT"/src/*.st)
for f in "${all_src[@]}"; do
    if has_configuration "$f"; then src_config+=("$f"); else src_files+=("$f"); fi
done
mapfile -t lib_files < <(sorted_glob "$ROOT"/test/lib/*.st)
mapfile -t tests < <(sorted_glob "$ROOT"/test/test_*.st)
mapfile -t units < <(sorted_glob "$ROOT"/test/unit_*.st)

pass=0; fail=0

# Step 1: src/ alone (with its own CONFIGURATION) must compile, link and run.
dir="$BUILD_DIR/src_compile"; mkdir -p "$dir"; st="$dir/all.st"; : > "$st"; : > "$st.map"
if [ ${#src_files[@]} -eq 0 ] || [ ${#src_config[@]} -eq 0 ]; then
    log "FAIL src_compile: need src/*.st with POUs and one file with CONFIGURATION"
    fail=$((fail + 1))
else
    for f in "${src_files[@]}" "${src_config[@]}"; do append_st "$f" "$st"; done
    if out=$(compile_st src_compile "$dir" "$st" -DSRC_ONLY); then
        if line=$("$dir/run" src_compile 2>&1); then pass=$((pass + 1)); else fail=$((fail + 1)); fi
        log "$line"
    else
        log "FAIL src_compile"; log "$out"; fail=$((fail + 1))
    fi
fi

# Step 2: every scenario / unit test = src POUs (without CONFIGURATION) + test/lib
#         + one test file + a generated CONFIGURATION running its PROGRAM every 10 ms.
if [ ${#tests[@]} -eq 0 ]; then
    log "FAIL no test/test_*.st scenarios found"
    fail=$((fail + 1))
fi
for t in "${tests[@]}" "${units[@]}"; do
    name="$(basename "$t" .st)"
    dir="$BUILD_DIR/$name"; mkdir -p "$dir"; st="$dir/all.st"; : > "$st"; : > "$st.map"
    prog="$(sed 's/\r$//' "$t" | grep -oiE '^[[:space:]]*PROGRAM[[:space:]]+[A-Za-z_][A-Za-z0-9_]*' | head -1 | awk '{print $2}')"
    if [ -z "$prog" ]; then
        log "FAIL $name: no PROGRAM found in ${t#$ROOT/}"; fail=$((fail + 1)); continue
    fi
    for f in "${src_files[@]}" "${lib_files[@]}" "$t"; do append_st "$f" "$st"; done
    printf '%s %s\n' "$(( $(wc -l < "$st") + 2 ))" "(generated-CONFIGURATION)" >> "$st.map"
    cat >> "$st" <<EOF
(* ---- generated by scripts/run_tests.sh ---- *)
CONFIGURATION TestConfig
    RESOURCE TestRes ON PLC
        TASK TestTask(INTERVAL := T#10ms, PRIORITY := 0);
        PROGRAM TestInst WITH TestTask : $prog;
    END_RESOURCE
END_CONFIGURATION
EOF
    if ! out=$(compile_st "$name" "$dir" "$st"); then
        log "FAIL $name (build)"; log "$out"; fail=$((fail + 1)); continue
    fi
    if "$dir/run" "$name" > "$dir/run.log" 2>&1; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
    fi
    tee -a "$RESULTS" < "$dir/run.log"
done

log "----"
log "TOTAL: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
