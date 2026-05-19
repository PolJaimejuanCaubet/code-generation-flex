#ifndef SYMTAB_H
#define SYMTAB_H

#define MAX_DIMS 8

typedef enum { TYPE_INT, TYPE_REAL, TYPE_CHAR, TYPE_BOOL, TYPE_ARRAY } VarType;

typedef struct {
    VarType base;
    int ndims;           /* 0 if not array, >=1 if array */
    int dims[MAX_DIMS];  /* size of each dimension */
} TypeInfo;

typedef struct Symbol {
    char      *name;
    TypeInfo   type;
    int        scope_level;
    struct Symbol *next;
} Symbol;

typedef struct Scope {
    Symbol      *symbols;
    struct Scope *parent;
    int          level;
} Scope;

void   scope_push(void);
void   scope_pop(void);
Symbol *sym_declare(const char *name, TypeInfo type);
Symbol *sym_lookup(const char *name);          /* visible in current scope chain */
Symbol *sym_lookup_local(const char *name);    /* only current scope */
const char *type_name(TypeInfo t);

extern Scope *current_scope;

#endif
