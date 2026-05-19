#include <stdio.h>
#include <stdlib.h>
#include <stdarg.h>
#include "codegen.h"

static int temp_count  = 0;
static int label_count = 0;

char *new_temp(void) {
    char *buf = malloc(16);
    snprintf(buf, 16, "t%d", temp_count++);
    return buf;
}

char *new_label(void) {
    char *buf = malloc(16);
    snprintf(buf, 16, "L%d", label_count++);
    return buf;
}

void emit(const char *fmt, ...) {
    va_list ap;
    printf("    ");
    va_start(ap, fmt);
    vprintf(fmt, ap);
    va_end(ap);
    printf("\n");
}

void emit_label(const char *label) {
    printf("%s:\n", label);
}
