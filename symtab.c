#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "symtab.h"

Scope *current_scope = NULL;

void scope_push(void) {
    Scope *s = malloc(sizeof(Scope));
    s->symbols = NULL;
    s->parent  = current_scope;
    s->level   = current_scope ? current_scope->level + 1 : 0;
    current_scope = s;
}

void scope_pop(void) {
    if (!current_scope) return;
    Symbol *sym = current_scope->symbols;
    while (sym) {
        Symbol *next = sym->next;
        free(sym->name);
        free(sym);
        sym = next;
    }
    Scope *parent = current_scope->parent;
    free(current_scope);
    current_scope = parent;
}

Symbol *sym_declare(const char *name, TypeInfo type) {
    if (sym_lookup_local(name)) {
        fprintf(stderr, "Error: variable '%s' ja declarada en aquest ambit\n", name);
        return NULL;
    }
    Symbol *s = malloc(sizeof(Symbol));
    s->name        = strdup(name);
    s->type        = type;
    s->scope_level = current_scope->level;
    s->next        = current_scope->symbols;
    current_scope->symbols = s;
    return s;
}

Symbol *sym_lookup(const char *name) {
    Scope *sc = current_scope;
    while (sc) {
        Symbol *s = sc->symbols;
        while (s) {
            if (strcmp(s->name, name) == 0) return s;
            s = s->next;
        }
        sc = sc->parent;
    }
    return NULL;
}

Symbol *sym_lookup_local(const char *name) {
    if (!current_scope) return NULL;
    Symbol *s = current_scope->symbols;
    while (s) {
        if (strcmp(s->name, name) == 0) return s;
        s = s->next;
    }
    return NULL;
}

const char *type_name(TypeInfo t) {
    if (t.base == TYPE_ARRAY) {
        static char buf[64];
        int n = snprintf(buf, sizeof(buf), "array[%d", t.dims[0]);
        for (int i = 1; i < t.ndims; i++)
            n += snprintf(buf + n, sizeof(buf) - n, "][%d", t.dims[i]);
        snprintf(buf + n, sizeof(buf) - n, "]");
        return buf;
    }
    switch (t.base) {
        case TYPE_INT:  return "int";
        case TYPE_REAL: return "real";
        case TYPE_CHAR: return "char";
        case TYPE_BOOL: return "bool";
        default:        return "unknown";
    }
}
