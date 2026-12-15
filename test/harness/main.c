/*
 * main.c - scan-loop harness for matiec (iec2c) generated code.
 *
 * This file contains NO control logic. It only:
 *   1. calls config_init__() once,
 *   2. runs config_run__() once per scan and advances virtual time by
 *      one task period (10 ms, read from common_ticktime__),
 *   3. reads the verdict variables the ST test program writes
 *      (%MW100 fails, %MW101 first failed check id, %MW102 last failed id,
 *       %MD100 executed checks, %MX100.0 done) and prints PASS/FAIL.
 *
 * Build with -DSRC_ONLY to link against src/ alone (no verdict variables):
 * it then just runs SRC_ONLY_SCANS scans to prove the program builds and runs.
 *
 * Exit code: 0 = PASS, 1 = FAIL (check failed, no checks, or timeout).
 */
#include <stdio.h>
#include <stdlib.h>
#include "iec_types_all.h"

TIME __CURRENT_TIME;
BOOL __DEBUG;

/* Storage for every located variable (%IX, %QX, %MW ...) the program uses.
 * The generated code expects a pointer named __<area><size><addr>. */
#define __LOCATED_VAR(type, name, ...) type __##name; type *name = &__##name;
#include "LOCATED_VARIABLES.h"
#undef __LOCATED_VAR

extern unsigned long long common_ticktime__; /* ns per tick, from the TASK */
void config_init__(void);
void config_run__(unsigned long tick);

#ifndef MAX_SCANS
#define MAX_SCANS 100000UL /* 1000 s of virtual time */
#endif
#ifndef SRC_ONLY_SCANS
#define SRC_ONLY_SCANS 1000UL
#endif

static void advance_time(void) {
    __CURRENT_TIME.tv_nsec += (long)common_ticktime__;
    while (__CURRENT_TIME.tv_nsec >= 1000000000L) {
        __CURRENT_TIME.tv_nsec -= 1000000000L;
        __CURRENT_TIME.tv_sec++;
    }
}

int main(int argc, char **argv) {
    const char *name = argc > 1 ? argv[1] : "test";
    unsigned long tick = 0;

    __CURRENT_TIME.tv_sec = 0;
    __CURRENT_TIME.tv_nsec = 0;
    config_init__();

#ifdef SRC_ONLY
    for (tick = 0; tick < SRC_ONLY_SCANS; tick++) {
        config_run__(tick);
        advance_time();
    }
    printf("PASS %s scans=%lu\n", name, tick);
    return 0;
#else
    INT prev_fails = 0;
    int reported = 0;
    for (tick = 0; tick < MAX_SCANS && !*__MX100_0; tick++) {
        config_run__(tick);
        /* scan number as seen by the ST program = tick + 1,
         * virtual time seen during that scan = tick * 10 ms */
        if (*__MW100 != prev_fails) {
            if (reported < 20)
                printf("  check failed: id=%d scan=%lu t=%lums\n", (int)*__MW102,
                       tick + 1, (unsigned long)(tick * (common_ticktime__ / 1000000ULL)));
            reported++;
            prev_fails = *__MW100;
        }
        advance_time();
    }

    if (!*__MX100_0) {
        printf("FAIL %s timeout: not done after %lu scans (fails=%d checks=%ld)\n", name, tick,
               (int)*__MW100, (long)*__MD100);
        return 1;
    }
    if (*__MD100 <= 0) {
        printf("FAIL %s no checks executed\n", name);
        return 1;
    }
    if (*__MW100 != 0) {
        printf("FAIL %s fails=%d first=%d last=%d checks=%ld scans=%lu\n", name, (int)*__MW100,
               (int)*__MW101, (int)*__MW102, (long)*__MD100, tick);
        return 1;
    }
    printf("PASS %s checks=%ld scans=%lu\n", name, (long)*__MD100, tick);
    return 0;
#endif
}
