#ifndef SYMTAB_H
#define SYMTAB_H

#define MAX_DIMS    8
#define MAX_FIELDS  32
#define MAX_PARAMS  16

typedef enum {
    TYPE_INT, TYPE_REAL, TYPE_CHAR, TYPE_BOOL,
    TYPE_ARRAY, TYPE_RECORD, TYPE_VOID
} VarType;

typedef struct {
    VarType base;
    int     ndims;
    int     dims[MAX_DIMS];
    char    record_name[64];   /* populated when base == TYPE_RECORD */
} TypeInfo;

/* ------------------------------------------------------------------ */
/* Variable symbol table (scope stack)                                 */
/* ------------------------------------------------------------------ */

typedef struct Symbol {
    char          *name;
    TypeInfo       type;
    int            scope_level;
    struct Symbol *next;
} Symbol;

typedef struct Scope {
    Symbol       *symbols;
    struct Scope *parent;
    int           level;
} Scope;

extern Scope *current_scope;

void    scope_push(void);
void    scope_pop(void);
Symbol *sym_declare(const char *name, TypeInfo type);
Symbol *sym_lookup(const char *name);
Symbol *sym_lookup_local(const char *name);
const char *type_name(TypeInfo t);

/* ------------------------------------------------------------------ */
/* Record type table                                                    */
/* ------------------------------------------------------------------ */

typedef struct {
    char    *name;
    TypeInfo type;
    int      offset;   /* word offset inside the record */
} RecordField;

typedef struct RecordType {
    char              *name;
    int                nfields;
    RecordField        fields[MAX_FIELDS];
    struct RecordType *next;
} RecordType;

RecordType  *record_declare(const char *name);
RecordType  *record_lookup(const char *name);
int          record_add_field(RecordType *rt, const char *fname, TypeInfo ftype);
RecordField *record_find_field(RecordType *rt, const char *fname);

/* ------------------------------------------------------------------ */
/* Function / action table                                             */
/* ------------------------------------------------------------------ */

typedef struct {
    char    *name;
    TypeInfo type;
} FuncParam;

typedef struct FuncDef {
    char          *name;
    TypeInfo       ret_type;    /* TYPE_VOID for actions */
    int            is_action;
    int            nparam;
    FuncParam      params[MAX_PARAMS];
    struct FuncDef*next;
} FuncDef;

FuncDef *func_declare(const char *name, TypeInfo ret_type, int is_action);
FuncDef *func_lookup(const char *name);
int      func_add_param(FuncDef *fd, const char *pname, TypeInfo ptype);

#endif
