#ifndef CODEGEN_H
#define CODEGEN_H

char *new_temp(void);
char *new_label(void);
void  emit(const char *fmt, ...);
void  emit_label(const char *label);

#endif
