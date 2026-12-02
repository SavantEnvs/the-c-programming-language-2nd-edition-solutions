/*
 * Whole-program driver for the K&R exercise programs (one program per binary).
 *
 * Each exercise is a complete program reading stdin (and, for some, argv). build.sh compiles the
 * exercise's own source with -Dmain=prog_main and links it with this file, so the program runs
 * unmodified. Usage: <target> <input-file>   (Mayhemfile: `@@`; AFL forks a fresh process per input,
 * so the programs' global state and their exit() calls are per-input by construction).
 *
 *   INPUT_ARGV=0  the whole input file is the program's stdin; argv = { progname }.
 *   INPUT_ARGV=1  the input's first line (up to '\n') is split on blanks into argv[1..];
 *                 the rest of the file is the program's stdin.
 *   ARGV_NO_FILES=1 (with INPUT_ARGV=1, for find.c): keep the leading "-..." option tokens and
 *                 ONE more token (the pattern); later tokens would be file names the program opens,
 *                 which would make the result depend on the host filesystem, not on the input.
 *
 * stdin is the input file itself (dup2 at the right offset), so nothing is written anywhere.
 * prog_main is the exercise's own main() (-Dmain=prog_main), or, for a target listed with
 * --entry=<file> in mayhem/targets.txt, the entry that file defines (mayhem/minscanf_dispatch.c).
 *
 * Two optional input-framing knobs (per target, from mayhem/targets.txt), for programs whose
 * every input would otherwise be a timeout in Mayhem's start-up smoketest ("A", or a long run of
 * A's/newlines/NULs, must terminate within the Mayhemfile timeout):
 *   STDIN_MAX=<n>          stdin is at most the first n bytes of the (post-argv) input
 *                          (cross_referencer.c appends line numbers to a recursive list:
 *                          quadratic in the number of repeated words).
 *   STDIN_FINAL_NEWLINE=1  stdin always ends with '\n' (undcl.c's line loop only stops at
 *                          '\n', so a last line without one never terminates).
 * Either knob delivers stdin through an anonymous memfd: still nothing is written to disk.
 *
 *   ZERO_MALLOC=1  the program's malloc() returns zero-filled memory (build.sh links it with
 *                  -Wl,--wrap=malloc, so only the exercise's own calls are redirected here).
 *                  cross_referencer.c's add_to_tree() reads the never-initialized
 *                  node_p->line_numbers of a fresh malloc'd node: under ASan (fill byte 0xbe)
 *                  EVERY input holding one non-noise word halts at its first word, so Mayhem's
 *                  start-up smoketest fails and the target records 0 edges. Zero-fill gives the
 *                  pointer the NULL value the program expects, so the rest of the program (word
 *                  reader, tree, line lists) is fuzzed; ASan still checks every access.
 */
#define _GNU_SOURCE /* memfd_create */
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

#ifndef INPUT_ARGV
#define INPUT_ARGV 0
#endif
#ifndef ARGV_NO_FILES
#define ARGV_NO_FILES 0
#endif
#ifndef STDIN_MAX
#define STDIN_MAX 0
#endif
#ifndef ZERO_MALLOC
#define ZERO_MALLOC 0
#endif
#ifndef STDIN_FINAL_NEWLINE
#define STDIN_FINAL_NEWLINE 0
#endif
#define MAX_ARGS 64
#define MAX_FIRST_LINE 4096

int prog_main(int argc, char *argv[]);

#if ZERO_MALLOC
void *__wrap_malloc(size_t size) { return calloc(1, size ? size : 1); }
#endif

int main(int argc, char *argv[]) {
    if (argc < 2) {
        fprintf(stderr, "usage: %s <input-file>\n", argv[0]);
        return 2;
    }
    int fd = open(argv[1], O_RDONLY);
    if (fd < 0) {
        perror(argv[1]);
        return 2;
    }

    int pargc = 1;
    char **pargv = calloc(MAX_ARGS + 2, sizeof(char *));
    pargv[0] = strdup(argv[0]);

#if INPUT_ARGV
    char line[MAX_FIRST_LINE + 1];
    ssize_t n = read(fd, line, MAX_FIRST_LINE);
    if (n < 0) n = 0;
    ssize_t len = 0;
    while (len < n && line[len] != '\n') len++;
    /* stdin starts right after the first line's newline (or at EOF of the first line) */
    lseek(fd, len < n ? len + 1 : len, SEEK_SET);
    line[len] = '\0';

    int non_option_tokens = 0;
    char *save = NULL;
    for (char *tok = strtok_r(line, " \t\r", &save); tok && pargc < MAX_ARGS;
         tok = strtok_r(NULL, " \t\r", &save)) {
#if ARGV_NO_FILES
        if (tok[0] != '-' || non_option_tokens) {
            if (non_option_tokens++) break;
        }
#endif
        /* each argument is its own exact-size heap block, so an overread of argv[i] is caught */
        pargv[pargc++] = strdup(tok);
    }
    (void)non_option_tokens;
#endif

#if STDIN_MAX > 0 || STDIN_FINAL_NEWLINE
    {
        int mfd = memfd_create("stdin", 0);
        if (mfd < 0) {
            perror("memfd_create");
            return 2;
        }
        char buf[4096];
        size_t total = 0;
        char last = '\n';
        for (;;) {
            size_t want = sizeof buf;
            if (STDIN_MAX > 0 && (size_t)STDIN_MAX - total < want) want = (size_t)STDIN_MAX - total;
            if (want == 0) break;
            ssize_t r = read(fd, buf, want);
            if (r <= 0) break;
            if (write(mfd, buf, (size_t)r) != r) {
                perror("write");
                return 2;
            }
            total += (size_t)r;
            last = buf[r - 1];
        }
        if (STDIN_FINAL_NEWLINE && last != '\n' && write(mfd, "\n", 1) != 1) {
            perror("write");
            return 2;
        }
        lseek(mfd, 0, SEEK_SET);
        close(fd);
        fd = mfd;
    }
#endif

    if (dup2(fd, STDIN_FILENO) < 0) {
        perror("dup2");
        return 2;
    }
    if (fd != STDIN_FILENO) close(fd);
    pargv[pargc] = NULL;
    return prog_main(pargc, pargv);
}
