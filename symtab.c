#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "symtab.h"

/* ------------------------------------------------------------------ */
/* Scope stack                                                          */
/* ------------------------------------------------------------------ */

Scope *current_scope = NULL;

void scope_push(void) {
    Scope *s  = malloc(sizeof(Scope));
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
    Symbol *s      = malloc(sizeof(Symbol));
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
        int i;
        for (i = 1; i < t.ndims; i++)
            n += snprintf(buf + n, sizeof(buf) - n, "][%d", t.dims[i]);
        snprintf(buf + n, sizeof(buf) - n, "]");
        return buf;
    }
    if (t.base == TYPE_RECORD) {
        static char rbuf[64];
        strncpy(rbuf, t.record_name, sizeof(rbuf) - 1);
        rbuf[sizeof(rbuf)-1] = '\0';
        return rbuf;
    }
    switch (t.base) {
        case TYPE_INT:  return "int";
        case TYPE_REAL: return "real";
        case TYPE_CHAR: return "char";
        case TYPE_BOOL: return "bool";
        case TYPE_VOID: return "void";
        default:        return "unknown";
    }
}

/* ------------------------------------------------------------------ */
/* Record type table                                                    */
/* ------------------------------------------------------------------ */

static RecordType *record_table = NULL;

RecordType *record_declare(const char *name) {
    if (record_lookup(name)) {
        fprintf(stderr, "Error: registre '%s' ja definit\n", name);
        return NULL;
    }
    RecordType *rt  = malloc(sizeof(RecordType));
    rt->name        = strdup(name);
    rt->nfields     = 0;
    rt->next        = record_table;
    record_table    = rt;
    return rt;
}

RecordType *record_lookup(const char *name) {
    RecordType *rt = record_table;
    while (rt) {
        if (strcmp(rt->name, name) == 0) return rt;
        rt = rt->next;
    }
    return NULL;
}

int record_add_field(RecordType *rt, const char *fname, TypeInfo ftype) {
    if (rt->nfields >= MAX_FIELDS) return 0;
    rt->fields[rt->nfields].name   = strdup(fname);
    rt->fields[rt->nfields].type   = ftype;
    rt->fields[rt->nfields].offset = rt->nfields;  /* 1 word per field */
    rt->nfields++;
    return 1;
}

RecordField *record_find_field(RecordType *rt, const char *fname) {
    int i;
    for (i = 0; i < rt->nfields; i++)
        if (strcmp(rt->fields[i].name, fname) == 0)
            return &rt->fields[i];
    return NULL;
}

/* ------------------------------------------------------------------ */
/* Function / action table                                             */
/* ------------------------------------------------------------------ */

static FuncDef *func_table = NULL;

FuncDef *func_declare(const char *name, TypeInfo ret_type, int is_action) {
    if (func_lookup(name)) {
        fprintf(stderr, "Error: funcio/accio '%s' ja definida\n", name);
        return NULL;
    }
    FuncDef *fd   = malloc(sizeof(FuncDef));
    fd->name      = strdup(name);
    fd->ret_type  = ret_type;
    fd->is_action = is_action;
    fd->nparam    = 0;
    fd->next      = func_table;
    func_table    = fd;
    return fd;
}

FuncDef *func_lookup(const char *name) {
    FuncDef *fd = func_table;
    while (fd) {
        if (strcmp(fd->name, name) == 0) return fd;
        fd = fd->next;
    }
    return NULL;
}

int func_add_param(FuncDef *fd, const char *pname, TypeInfo ptype) {
    if (fd->nparam >= MAX_PARAMS) return 0;
    fd->params[fd->nparam].name = strdup(pname);
    fd->params[fd->nparam].type = ptype;
    fd->nparam++;
    return 1;
}
