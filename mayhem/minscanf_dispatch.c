/*
 * Format-driven entry for chapter_7/exercise_7_04/minscanf.c (target ex7_04_minscanf).
 *
 * The exercise's own main() calls minscanf() with eight fixed one-letter formats, so with the input
 * on stdin only, the format walker (minscanf's `switch`) runs the same path on every input. This
 * entry replaces that main (build.sh compiles minscanf.c with -Dmain=minscanf_fixed_main and links
 * this file as prog_main; mayhem/stdin_argv_main.c, built with INPUT_ARGV=1, still owns input
 * delivery): the input's first line is the FORMAT, the rest is minscanf's stdin.
 *
 *   input  = <format line> '\n' <stdin for the scanf calls>
 *
 * The driver splits the first line on blanks into argv[1..]; they are re-joined with one ' ' (blanks
 * are plain characters to minscanf's walker, which skips every non-'%' byte). The format is one
 * exact-size heap block, so a walk past its terminator (e.g. a format ending in '%': `*++format` reads
 * the NUL, then the loop's `++format` steps past it) is caught by ASan.
 *
 * minscanf's contract (as for scanf) is one destination pointer per conversion, of the type its
 * `switch` va_args: d,i -> int*; o,u,x -> unsigned int*; c -> char*; s -> char*; e,f,g -> float*;
 * any other letter after '%' consumes none. This entry walks the format with the SAME rule and hands
 * minscanf one correctly-typed destination per conversion, each its own heap block (the %s buffer is
 * char[100], the size the exercise's main uses). A format with more conversions than MAX_CONV is
 * rejected (exit 0) before minscanf runs: it would need more arguments than are passed.
 */
#include <stdlib.h>
#include <string.h>

#define MAX_CONV 16
#define STR_SIZE 100 /* minscanf.c main(): char str[100] */

void minscanf(const char *format, ...);

static void *dest_for(char conv) {
    switch (conv) {
    case 'd':
    case 'i':
        return calloc(1, sizeof(int));
    case 'o':
    case 'u':
    case 'x':
        return calloc(1, sizeof(unsigned int));
    case 'c':
        return calloc(1, sizeof(char));
    case 's':
        return calloc(1, STR_SIZE);
    case 'e':
    case 'f':
    case 'g':
        return calloc(1, sizeof(float));
    default:
        return NULL; /* no va_arg consumed */
    }
}

int prog_main(int argc, char *argv[]) {
    size_t len = 0;
    for (int i = 1; i < argc; i++) len += strlen(argv[i]) + 1;
    char *format = malloc(len ? len : 1);
    format[0] = '\0';
    for (int i = 1; i < argc; i++) {
        if (i > 1) strcat(format, " ");
        strcat(format, argv[i]);
    }

    void *dest[MAX_CONV] = {0};
    int n = 0;
    for (const char *p = format; *p != '\0'; ++p) {
        if (*p != '%') continue;
        char conv = *++p;
        void *d = dest_for(conv);
        if (d) {
            if (n == MAX_CONV) return 0; /* more conversions than arguments: rejected */
            dest[n++] = d;
        }
        if (conv == '\0') break; /* our own walk stops here; minscanf's is what is fuzzed */
    }

    minscanf(format, dest[0], dest[1], dest[2], dest[3], dest[4], dest[5], dest[6], dest[7], dest[8],
             dest[9], dest[10], dest[11], dest[12], dest[13], dest[14], dest[15]);
    return 0;
}
