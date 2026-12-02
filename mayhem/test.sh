#!/usr/bin/env bash
#
# mayhem/test.sh — known-answer tests over the exercise programs (built by mayhem/build.sh with
# normal flags into mayhem/out/plain/). Upstream ships no test suite; each case feeds a fixed input
# (inline here, or one of upstream's own sample files) and compares the program's output with the
# exact expected text, so a neutered program (exit(0), no output) fails every case.
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${SRC:=/mayhem}"
cd "$SRC"

emit_ctrf() {
  local tool="$1" passed="$2" failed="$3" skipped="${4:-0}" pending="${5:-0}" other="${6:-0}"
  local tests=$(( passed + failed + skipped + pending + other ))
  cat > "${CTRF_REPORT:-$SRC/ctrf-report.json}" <<JSON
{
  "results": {
    "tool": { "name": "$tool" },
    "summary": {
      "tests": $tests,
      "passed": $passed,
      "failed": $failed,
      "pending": $pending,
      "skipped": $skipped,
      "other": $other
    }
  }
}
JSON
  printf 'CTRF {"results":{"tool":{"name":"%s"},"summary":{"tests":%d,"passed":%d,"failed":%d,"pending":%d,"skipped":%d,"other":%d}}}\n' \
    "$tool" "$tests" "$passed" "$failed" "$pending" "$skipped" "$other"
  [ "$failed" -eq 0 ]
}

BIN="$SRC/mayhem/out/plain"
passed=0 failed=0

# kat <name> <expected-output> <program> [args...]   (stdin is the case's input)
kat() {
  local name="$1" want="$2" prog="$3"; shift 3
  local got
  if [ ! -x "$BIN/$prog" ]; then
    echo "FAIL $name: $BIN/$prog missing (build.sh should have built it)"; failed=$((failed + 1)); return
  fi
  got=$("$BIN/$prog" "$@" 2>&1)
  if [ "$got" == "$want" ]; then
    echo "PASS $name"; passed=$((passed + 1))
  else
    echo "FAIL $name"; diff <(printf '%s\n' "$want") <(printf '%s\n' "$got") | head -20; failed=$((failed + 1))
  fi
}

kat calculator_rpn 'result: 9' ex4_10_calculator < <(printf '1 2 + 3 *\n')
kat variables_rpn 'result: 9' ex4_06_variables < <(printf '1 2 + 3 *\n')
kat expr_argv 'result: 14.000' ex5_10_expr 2 3 4 + '*'
kat sort_numeric $'1\n2\n10\n33' ex5_17_sort -n < <(printf '10\n2\n33\n1\n')
kat sort_reverse_fold $'Cherry\nBanana\napple' ex5_17_sort -rf < <(printf 'Banana\napple\nCherry\n')
kat sort_fields "$(printf '%s\n' '87423       Volkswagen  2001-01-01' '642396      Fiat        2002-02-02' \
    '3900063521  Renault     2003-03-03' '3900083151  Audi        2003-03-03' '3900083151  audi        2003-03-03')" \
    ex5_17_sort -1n -2f < chapter_5/exercise_5_17/file_in.txt
kat dcl 'x: function returning pointer to array[] of pointer to function returning char' \
    ex5_20_dcl < <(printf 'char (*(*x())[])()\n')
kat undcl $'int *x\nchar **argv' ex5_19_undcl < <(printf 'x * int\nargv * * char\n')
kat define $'#define MAX 100\nint a[100];\nchar *s = "MAX";' ex6_06_define < <(printf '#define MAX 100\nint a[MAX];\nchar *s = "MAX";\n')
kat words_frequency $'   2 b\n   1 a' ex6_04_words_frequency < <(printf 'b a b\n')
kat count_c_keywords $'   2 int\n   1 return\n   1 void' ex6_01_count_c_keywords < <(printf 'int main(void) { int x; return x; }\n')
kat escape $'a\tb\na\\tb\\n\na\tb' ex3_02_escape < <(printf 'a\tb\n')
kat expand 'abcde: abcde 0123: 0123' ex3_03_expand < <(printf 'a-e: abcde 0-3: 0123')
kat remove_comments 'int a;  char *s = "/* not */"; ' ex1_23_c_remove_comments < <(printf 'int a; /* c */ char *s = "/* not */"; // x\n')
kat tail $'9. with. It’s natural to start asking some questions about this problem. Why is\n10. intelligence so hard to define? What makes it so special? Is even possible to\n11. define what it is?' \
    ex5_13_tail -3 < chapter_5/exercise_5_13/file_in.txt
kat find_n $'2: bar foo\n3: foo' ex7_07_find -n foo < <(printf 'abc\nbar foo\nfoo\n')
kat find_x $'abc' ex7_07_find -x foo < <(printf 'abc\nbar foo\nfoo\n')
kat print_octal 'x\377y' ex7_02_print -o < <(printf 'x\377y')
kat print_hex 'x\ffy' ex7_02_print -x < <(printf 'x\377y')
kat minscanf "$(printf '%s\n' 'decimal: 12' 'integer: -7' 'octal: 17' 'unsigned_decimal: 5' 'hexadecimal_integer: 1f' \
    'character:  ' 'str: zword' 'float_point_number: 2.500000')" ex7_04_minscanf < <(printf '12 -7 17 5 1f zword 2.5\n')

echo "passed=$passed failed=$failed"
emit_ctrf "kat-sh" "$passed" "$failed" 0
