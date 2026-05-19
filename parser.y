%{
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "symtab.h"
#include "codegen.h"

extern int yylex(void);
extern int line_num;
void yyerror(const char *s);

/* ------------------------------------------------------------------ */
/* Global compiler state                                               */
/* ------------------------------------------------------------------ */

static FuncDef    *current_func   = NULL;  /* function/action being compiled */
static RecordType *current_record = NULL;  /* record type being defined */

/* Switch stack (for nested switches) */
#define MAX_SWITCH_DEPTH 8
static char *sw_expr[MAX_SWITCH_DEPTH];
static char *sw_end[MAX_SWITCH_DEPTH];
static int   sw_depth = 0;

/* ------------------------------------------------------------------ */
/* Helpers                                                             */
/* ------------------------------------------------------------------ */

static TypeInfo make_type(VarType base) {
    TypeInfo t;
    t.base  = base;
    t.ndims = 0;
    t.record_name[0] = '\0';
    int i; for (i = 0; i < MAX_DIMS; i++) t.dims[i] = 0;
    return t;
}

static TypeInfo make_record_type(const char *rname) {
    TypeInfo t = make_type(TYPE_RECORD);
    strncpy(t.record_name, rname, sizeof(t.record_name) - 1);
    return t;
}

static int types_compatible(TypeInfo a, TypeInfo b) {
    if (a.base == b.base) return 1;
    if ((a.base == TYPE_INT || a.base == TYPE_REAL) &&
        (b.base == TYPE_INT || b.base == TYPE_REAL)) return 1;
    return 0;
}

/*
 * Flat-offset for N-D array using Horner's method.
 * Frees all idx_places entries; returns new_temp() (caller must free).
 */
static char *emit_nd_offset(const char **idx_places, int nidx,
                             const int *dims, int ndims)
{
    char *offset = strdup(idx_places[0]);
    int i;
    for (i = 1; i < nidx && i < ndims; i++) {
        char *tmp1 = new_temp();
        emit("%s = %s * %d", tmp1, offset, dims[i]);
        char *tmp2 = new_temp();
        emit("%s = %s + %s", tmp2, tmp1, idx_places[i]);
        free(offset); free(tmp1);
        offset = tmp2;
    }
    return offset;
}

/* Emit int->real coercion if needed; returns (possibly new) place. */
static char *maybe_coerce(const char *place, TypeInfo src, TypeInfo dst) {
    if (dst.base == TYPE_REAL && src.base == TYPE_INT) {
        char *t = new_temp();
        emit("%s = (real) %s", t, place);
        return t;
    }
    return (char *)place;
}

/* Emit all params then the call; returns place for result (or NULL). */
static char *emit_call(FuncDef *fd, const char **places, const TypeInfo *types,
                        int nargs, int as_expr)
{
    int i;
    /* type check */
    for (i = 0; i < nargs; i++) {
        if (!types_compatible(fd->params[i].type, types[i]))
            fprintf(stderr,
                "Error: parametre %d de '%s': tipus incompatible (linia %d)\n",
                i + 1, fd->name, line_num);
    }
    for (i = 0; i < nargs; i++)
        emit("param %s", places[i]);

    if (as_expr) {
        char *t = new_temp();
        emit("%s = call %s, %d", t, fd->name, nargs);
        return t;
    } else {
        emit("call %s, %d", fd->name, nargs);
        return NULL;
    }
}
%}

/* ------------------------------------------------------------------ */
/* Union                                                               */
/* ------------------------------------------------------------------ */

%union {
    int    ival;
    double rval;
    char   cval;
    char  *sval;
    struct {
        char    *place;
        TypeInfo type;
    } expr;
    TypeInfo tinfo;
    struct { int count; int  vals[MAX_DIMS];   } dimlist;
    struct { int count; char*places[MAX_DIMS]; } idxlist;
    struct {
        int      count;
        char    *places[MAX_PARAMS];
        TypeInfo types[MAX_PARAMS];
    } arglist;
}

/* ------------------------------------------------------------------ */
/* Tokens                                                              */
/* ------------------------------------------------------------------ */

%token <sval>  ID RECORD_TYPE_ID
%token <ival>  INT_LIT TRUE_LIT FALSE_LIT
%token <rval>  REAL_LIT
%token <cval>  CHAR_LIT

%token INT REAL CHAR BOOL
%token IF ELSE WHILE REPEAT UNTIL FOR PROGRAM
%token EQ NEQ LE GE AND OR
%token SWITCH CASE DEFAULT BREAK
%token FUNCTION ACTION RETURN
%token RECORD

%type <expr>    expr
%type <tinfo>   type
%type <dimlist> dim_list
%type <idxlist> idx_list
%type <arglist> arg_list args

/* ------------------------------------------------------------------ */
/* Precedence                                                          */
/* ------------------------------------------------------------------ */

%left OR
%left AND
%left EQ NEQ
%left '<' '>' LE GE
%left '+' '-'
%left '*' '/'
%right '!' UMINUS

%start program

%%

/* ================================================================== */
/* Top-level: optional definitions before program                     */
/* ================================================================== */

program
    : top_def_list PROGRAM ID
        { scope_push(); printf("# Program: %s\n", $3); free($3); }
      block
        { scope_pop(); }
    ;

top_def_list
    : /* empty */
    | top_def_list record_def
    | top_def_list func_def
    | top_def_list action_def
    ;

/* ================================================================== */
/* Record definitions                                                 */
/* ================================================================== */

record_def
    : RECORD ID
        {
            RecordType *rt = record_declare($2);
            current_record = rt;
            printf("# record %s\n", $2);
            free($2);
        }
      '{' field_list '}'
        { current_record = NULL; }
    ;

field_list
    : /* empty */
    | field_list type ID ';'
        {
            if (current_record) {
                record_add_field(current_record, $3, $2);
                printf("    # field %s : %s\n", $3, type_name($2));
            }
            free($3);
        }
    ;

/* ================================================================== */
/* Function / action definitions                                      */
/* ================================================================== */

/*
 * func_def: FUNCTION type ID {mid: declare + push scope} '(' params ')' body
 * The mid-rule action fires after parsing the function name, so the
 * function is registered before its body (allowing recursion).
 */
func_def
    : FUNCTION type ID
        {
            FuncDef *fd = func_declare($3, $2, 0);
            current_func = fd;
            scope_push();
            printf("begin_func %s\n", $3);
            $<sval>$ = $3;   /* $4 in final action */
        }
      '(' param_list ')' '{' decl_list stmt_list '}'
        {
            printf("end_func %s\n", $<sval>4);
            free($<sval>4);
            scope_pop();
            current_func = NULL;
        }
    ;

action_def
    : ACTION ID
        {
            TypeInfo void_t = make_type(TYPE_VOID);
            FuncDef *fd = func_declare($2, void_t, 1);
            current_func = fd;
            scope_push();
            printf("begin_action %s\n", $2);
            $<sval>$ = $2;   /* $3 in final action */
        }
      '(' param_list ')' '{' decl_list stmt_list '}'
        {
            printf("end_action %s\n", $<sval>3);
            free($<sval>3);
            scope_pop();
            current_func = NULL;
        }
    ;

param_list
    : /* empty */
    | params
    ;

params
    : type ID
        {
            if (current_func) {
                func_add_param(current_func, $2, $1);
                sym_declare($2, $1);
                emit("# param %s : %s", $2, type_name($1));
            }
            free($2);
        }
    | params ',' type ID
        {
            if (current_func) {
                func_add_param(current_func, $4, $3);
                sym_declare($4, $3);
                emit("# param %s : %s", $4, type_name($3));
            }
            free($4);
        }
    ;

/* ================================================================== */
/* Blocks and declarations                                            */
/* ================================================================== */

block
    : '{' { scope_push(); } decl_list stmt_list '}'
        { scope_pop(); }
    ;

decl_list
    : /* empty */
    | decl_list decl
    ;

dim_list
    : '[' INT_LIT ']'
        { $$.count = 1; $$.vals[0] = $2; }
    | dim_list '[' INT_LIT ']'
        {
            $$ = $1;
            if ($$.count < MAX_DIMS)
                $$.vals[$$.count++] = $3;
            else
                fprintf(stderr, "Error: massa dimensions (max %d) linia %d\n",
                        MAX_DIMS, line_num);
        }
    ;

decl
    : type ID ';'
        {
            if (!sym_declare($2, $1))
                fprintf(stderr, "Linia %d\n", line_num);
            free($2);
        }
    | type dim_list ID ';'
        {
            TypeInfo t = make_type(TYPE_ARRAY);
            t.ndims = $2.count;
            int i; for (i = 0; i < $2.count; i++) t.dims[i] = $2.vals[i];
            if (!sym_declare($3, t)) fprintf(stderr, "Linia %d\n", line_num);
            printf("    # array %s", $3);
            for (i = 0; i < $2.count; i++) printf("[%d]", $2.vals[i]);
            printf("\n");
            free($3);
        }
    | RECORD_TYPE_ID ID ';'
        {
            /* record variable: lexer guarantees $1 is a known record type */
            TypeInfo t = make_record_type($1);
            if (!sym_declare($2, t))
                fprintf(stderr, "Linia %d\n", line_num);
            free($1); free($2);
        }
    ;

type
    : INT   { $$ = make_type(TYPE_INT);  }
    | REAL  { $$ = make_type(TYPE_REAL); }
    | CHAR  { $$ = make_type(TYPE_CHAR); }
    | BOOL  { $$ = make_type(TYPE_BOOL); }
    ;

/* ================================================================== */
/* Statements                                                         */
/* ================================================================== */

stmt_list
    : /* empty */
    | stmt_list stmt
    ;

stmt
    : assignment_stmt
    | call_stmt
    | if_stmt
    | while_stmt
    | repeat_stmt
    | for_stmt
    | switch_stmt
    | return_stmt
    | block
    | ';'
    ;

/* -------- Assignment -------- */

idx_list
    : '[' expr ']'
        { $$.count = 1; $$.places[0] = $2.place; }
    | idx_list '[' expr ']'
        {
            $$ = $1;
            if ($$.count < MAX_DIMS)
                $$.places[$$.count++] = $3.place;
            else { free($3.place); }
        }
    ;

assignment_stmt
    : ID '=' expr ';'
        {
            Symbol *sym = sym_lookup($1);
            if (!sym) {
                fprintf(stderr,
                    "Error: variable '%s' no declarada (linia %d)\n", $1, line_num);
            } else if (!types_compatible(sym->type, $3.type)) {
                fprintf(stderr,
                    "Error: tipus incompatibles en assignacio de '%s' (linia %d)\n",
                    $1, line_num);
            } else {
                char *src = maybe_coerce($3.place, $3.type, sym->type);
                emit("%s = %s", $1, src);
                if (src != $3.place) free(src);
            }
            free($1);
            if ($3.place) free($3.place);
        }
    | ID idx_list '=' expr ';'
        {
            Symbol *sym = sym_lookup($1);
            if (!sym) {
                fprintf(stderr,
                    "Error: variable '%s' no declarada (linia %d)\n", $1, line_num);
            } else if (sym->type.base != TYPE_ARRAY) {
                fprintf(stderr,
                    "Error: '%s' no es un array (linia %d)\n", $1, line_num);
            } else if (sym->type.ndims != $2.count) {
                fprintf(stderr,
                    "Error: '%s' te %d dimensions, donats %d (linia %d)\n",
                    $1, sym->type.ndims, $2.count, line_num);
            } else {
                char *offset = emit_nd_offset(
                    (const char **)$2.places, $2.count,
                    sym->type.dims, sym->type.ndims);
                emit("%s[%s] = %s", $1, offset, $4.place);
                free(offset);
            }
            free($1);
            int i; for (i = 0; i < $2.count; i++) free($2.places[i]);
            if ($4.place) free($4.place);
        }
    | ID '.' ID '=' expr ';'
        {
            Symbol *sym = sym_lookup($1);
            if (!sym) {
                fprintf(stderr,
                    "Error: variable '%s' no declarada (linia %d)\n", $1, line_num);
            } else if (sym->type.base != TYPE_RECORD) {
                fprintf(stderr,
                    "Error: '%s' no es un registre (linia %d)\n", $1, line_num);
            } else {
                RecordType  *rt = record_lookup(sym->type.record_name);
                RecordField *rf = rt ? record_find_field(rt, $3) : NULL;
                if (!rf) {
                    fprintf(stderr,
                        "Error: camp '%s' no existeix al registre '%s' (linia %d)\n",
                        $3, sym->type.record_name, line_num);
                } else if (!types_compatible(rf->type, $5.type)) {
                    fprintf(stderr,
                        "Error: tipus incompatible en assignacio al camp '%s' (linia %d)\n",
                        $3, line_num);
                } else {
                    char *src = maybe_coerce($5.place, $5.type, rf->type);
                    emit("%s.%s = %s", $1, $3, src);
                    if (src != $5.place) free(src);
                }
            }
            free($1); free($3);
            if ($5.place) free($5.place);
        }
    ;

/* -------- Action / function call as statement -------- */

arg_list
    : /* empty */ { $$.count = 0; }
    | args        { $$ = $1; }
    ;

args
    : expr
        {
            $$.count      = 1;
            $$.places[0]  = $1.place;
            $$.types[0]   = $1.type;
        }
    | args ',' expr
        {
            $$ = $1;
            if ($$.count < MAX_PARAMS) {
                $$.places[$$.count] = $3.place;
                $$.types[$$.count]  = $3.type;
                $$.count++;
            } else {
                free($3.place);
            }
        }
    ;

call_stmt
    : ID '(' arg_list ')' ';'
        {
            FuncDef *fd = func_lookup($1);
            if (!fd) {
                fprintf(stderr,
                    "Error: funcio/accio '%s' no definida (linia %d)\n", $1, line_num);
            } else if (fd->nparam != $3.count) {
                fprintf(stderr,
                    "Error: '%s' espera %d params, donats %d (linia %d)\n",
                    $1, fd->nparam, $3.count, line_num);
            } else {
                emit_call(fd, (const char **)$3.places,
                          $3.types, $3.count, 0 /*no result*/);
            }
            free($1);
            int i; for (i = 0; i < $3.count; i++) free($3.places[i]);
        }
    ;

/* -------- If / else -------- */

if_stmt
    : IF '(' expr ')'
        {
            char *lfalse = new_label();
            emit("ifFalse %s goto %s", $3.place, lfalse);
            if ($3.place) free($3.place);
            $<sval>$ = lfalse;
        }
      stmt
        {
            char *lend = new_label();
            emit("goto %s", lend);
            emit_label($<sval>5);
            free($<sval>5);
            $<sval>$ = lend;
        }
      opt_else
        {
            emit_label($<sval>7);
            free($<sval>7);
        }
    ;

opt_else
    : /* empty */
    | ELSE stmt
    ;

/* -------- While -------- */

while_stmt
    : WHILE
        {
            char *lstart = new_label();
            emit_label(lstart);
            $<sval>$ = lstart;
        }
      '(' expr ')'
        {
            char *lend = new_label();
            emit("ifFalse %s goto %s", $4.place, lend);
            if ($4.place) free($4.place);
            $<sval>$ = lend;
        }
      stmt
        {
            emit("goto %s", $<sval>2);
            free($<sval>2);
            emit_label($<sval>6);
            free($<sval>6);
        }
    ;

/* -------- Repeat/Until -------- */

repeat_stmt
    : REPEAT
        {
            char *lstart = new_label();
            emit_label(lstart);
            $<sval>$ = lstart;
        }
      stmt UNTIL '(' expr ')' ';'
        {
            emit("ifFalse %s goto %s", $6.place, $<sval>2);
            if ($6.place) free($6.place);
            free($<sval>2);
        }
    ;

/* -------- For -------- */

for_stmt
    : FOR '(' ID '=' expr ';'
        {
            Symbol *sym = sym_lookup($3);
            if (!sym)
                fprintf(stderr,
                    "Error: variable '%s' no declarada (linia %d)\n", $3, line_num);
            else
                emit("%s = %s", $3, $5.place);
            if ($5.place) free($5.place);
            char *lstart = new_label();
            emit_label(lstart);
            $<sval>$ = lstart;
        }
      expr ';' ID '=' expr ')'
        {
            char *lend = new_label();
            emit("ifFalse %s goto %s", $8.place, lend);
            if ($8.place) free($8.place);
            $<sval>$ = lend;
        }
      stmt
        {
            Symbol *sym = sym_lookup($10);
            if (sym) emit("%s = %s", $10, $12.place);
            if ($12.place) free($12.place);
            free($10); free($3);
            emit("goto %s", $<sval>7);
            free($<sval>7);
            emit_label($<sval>14);
            free($<sval>14);
        }
    ;

/* -------- Switch -------- */
/*
   switch (expr) {
       case VAL: stmts break;
       default:  stmts
   }

   3AC:
       tN = expr
       tM = tN == VAL
       ifFalse tM goto Lnext
       <stmts>
       goto Lend
   Lnext:
       ...
   Lend:
*/

switch_stmt
    : SWITCH '(' expr ')'
        {
            if (sw_depth < MAX_SWITCH_DEPTH) {
                sw_expr[sw_depth] = $3.place;
                sw_end[sw_depth]  = new_label();
                sw_depth++;
            } else {
                fprintf(stderr, "Error: switch massa niats (linia %d)\n", line_num);
                free($3.place);
            }
        }
      '{' case_list opt_default '}'
        {
            sw_depth--;
            emit_label(sw_end[sw_depth]);
            free(sw_expr[sw_depth]);
            free(sw_end[sw_depth]);
        }
    ;

case_list
    : /* empty */
    | case_list CASE INT_LIT ':'
        {
            char *lnext = new_label();
            char *t     = new_temp();
            emit("%s = %s == %d", t, sw_expr[sw_depth - 1], $3);
            emit("ifFalse %s goto %s", t, lnext);
            free(t);
            $<sval>$ = lnext;
        }
      stmt_list BREAK ';'
        {
            emit("goto %s", sw_end[sw_depth - 1]);
            emit_label($<sval>5);
            free($<sval>5);
        }
    ;

opt_default
    : /* empty */
    | DEFAULT ':' stmt_list
    ;

/* -------- Return -------- */

return_stmt
    : RETURN expr ';'
        {
            if (!current_func) {
                fprintf(stderr,
                    "Error: return fora d'una funcio (linia %d)\n", line_num);
            } else if (current_func->is_action) {
                fprintf(stderr,
                    "Error: les accions no retornen valor (linia %d)\n", line_num);
            } else if (!types_compatible(current_func->ret_type, $2.type)) {
                fprintf(stderr,
                    "Error: tipus de retorn incompatible (linia %d)\n", line_num);
            } else {
                char *src = maybe_coerce($2.place, $2.type, current_func->ret_type);
                emit("return %s", src);
                if (src != $2.place) free(src);
            }
            if ($2.place) free($2.place);
        }
    | RETURN ';'
        {
            if (!current_func)
                fprintf(stderr,
                    "Error: return fora d'una funcio/accio (linia %d)\n", line_num);
            else
                emit("return");
        }
    ;

/* ================================================================== */
/* Expressions                                                        */
/* ================================================================== */

expr
    : expr '+' expr
        {
            TypeInfo rt = ($1.type.base==TYPE_REAL||$3.type.base==TYPE_REAL)
                          ? make_type(TYPE_REAL) : make_type(TYPE_INT);
            char *t = new_temp();
            emit("%s = %s + %s", t, $1.place, $3.place);
            free($1.place); free($3.place);
            $$.place = t; $$.type = rt;
        }
    | expr '-' expr
        {
            TypeInfo rt = ($1.type.base==TYPE_REAL||$3.type.base==TYPE_REAL)
                          ? make_type(TYPE_REAL) : make_type(TYPE_INT);
            char *t = new_temp();
            emit("%s = %s - %s", t, $1.place, $3.place);
            free($1.place); free($3.place);
            $$.place = t; $$.type = rt;
        }
    | expr '*' expr
        {
            TypeInfo rt = ($1.type.base==TYPE_REAL||$3.type.base==TYPE_REAL)
                          ? make_type(TYPE_REAL) : make_type(TYPE_INT);
            char *t = new_temp();
            emit("%s = %s * %s", t, $1.place, $3.place);
            free($1.place); free($3.place);
            $$.place = t; $$.type = rt;
        }
    | expr '/' expr
        {
            TypeInfo rt = ($1.type.base==TYPE_REAL||$3.type.base==TYPE_REAL)
                          ? make_type(TYPE_REAL) : make_type(TYPE_INT);
            char *t = new_temp();
            emit("%s = %s / %s", t, $1.place, $3.place);
            free($1.place); free($3.place);
            $$.place = t; $$.type = rt;
        }
    | expr AND expr
        {
            if ($1.type.base!=TYPE_BOOL||$3.type.base!=TYPE_BOOL)
                fprintf(stderr,"Error: && requereix bool (linia %d)\n",line_num);
            char *t = new_temp();
            emit("%s = %s && %s", t, $1.place, $3.place);
            free($1.place); free($3.place);
            $$.place = t; $$.type = make_type(TYPE_BOOL);
        }
    | expr OR expr
        {
            if ($1.type.base!=TYPE_BOOL||$3.type.base!=TYPE_BOOL)
                fprintf(stderr,"Error: || requereix bool (linia %d)\n",line_num);
            char *t = new_temp();
            emit("%s = %s || %s", t, $1.place, $3.place);
            free($1.place); free($3.place);
            $$.place = t; $$.type = make_type(TYPE_BOOL);
        }
    | '!' expr
        {
            if ($2.type.base!=TYPE_BOOL)
                fprintf(stderr,"Error: ! requereix bool (linia %d)\n",line_num);
            char *t = new_temp();
            emit("%s = ! %s", t, $2.place);
            free($2.place);
            $$.place = t; $$.type = make_type(TYPE_BOOL);
        }
    | expr EQ expr
        {
            char *t = new_temp();
            emit("%s = %s == %s", t, $1.place, $3.place);
            free($1.place); free($3.place);
            $$.place = t; $$.type = make_type(TYPE_BOOL);
        }
    | expr NEQ expr
        {
            char *t = new_temp();
            emit("%s = %s != %s", t, $1.place, $3.place);
            free($1.place); free($3.place);
            $$.place = t; $$.type = make_type(TYPE_BOOL);
        }
    | expr '<' expr
        {
            char *t = new_temp();
            emit("%s = %s < %s", t, $1.place, $3.place);
            free($1.place); free($3.place);
            $$.place = t; $$.type = make_type(TYPE_BOOL);
        }
    | expr '>' expr
        {
            char *t = new_temp();
            emit("%s = %s > %s", t, $1.place, $3.place);
            free($1.place); free($3.place);
            $$.place = t; $$.type = make_type(TYPE_BOOL);
        }
    | expr LE expr
        {
            char *t = new_temp();
            emit("%s = %s <= %s", t, $1.place, $3.place);
            free($1.place); free($3.place);
            $$.place = t; $$.type = make_type(TYPE_BOOL);
        }
    | expr GE expr
        {
            char *t = new_temp();
            emit("%s = %s >= %s", t, $1.place, $3.place);
            free($1.place); free($3.place);
            $$.place = t; $$.type = make_type(TYPE_BOOL);
        }
    | '-' expr %prec UMINUS
        {
            char *t = new_temp();
            emit("%s = - %s", t, $2.place);
            free($2.place);
            $$.place = t; $$.type = $2.type;
        }
    | '(' expr ')'
        { $$ = $2; }
    | INT_LIT
        {
            char *t = new_temp();
            emit("%s = %d", t, $1);
            $$.place = t; $$.type = make_type(TYPE_INT);
        }
    | REAL_LIT
        {
            char *t = new_temp();
            emit("%s = %f", t, $1);
            $$.place = t; $$.type = make_type(TYPE_REAL);
        }
    | CHAR_LIT
        {
            char *t = new_temp();
            emit("%s = '%c'", t, $1);
            $$.place = t; $$.type = make_type(TYPE_CHAR);
        }
    | TRUE_LIT
        {
            char *t = new_temp();
            emit("%s = true", t);
            $$.place = t; $$.type = make_type(TYPE_BOOL);
        }
    | FALSE_LIT
        {
            char *t = new_temp();
            emit("%s = false", t);
            $$.place = t; $$.type = make_type(TYPE_BOOL);
        }
    | ID
        {
            Symbol *sym = sym_lookup($1);
            if (!sym) {
                fprintf(stderr,
                    "Error: variable '%s' no declarada (linia %d)\n", $1, line_num);
                $$.place = strdup($1); $$.type = make_type(TYPE_INT);
            } else {
                $$.place = strdup($1); $$.type = sym->type;
            }
            free($1);
        }
    | ID idx_list
        {
            Symbol *sym = sym_lookup($1);
            if (!sym) {
                fprintf(stderr,
                    "Error: variable '%s' no declarada (linia %d)\n", $1, line_num);
                $$.place = strdup("?"); $$.type = make_type(TYPE_INT);
            } else if (sym->type.base != TYPE_ARRAY) {
                fprintf(stderr,
                    "Error: '%s' no es un array (linia %d)\n", $1, line_num);
                $$.place = strdup("?"); $$.type = make_type(TYPE_INT);
            } else if (sym->type.ndims != $2.count) {
                fprintf(stderr,
                    "Error: '%s' te %d dimensions, donats %d (linia %d)\n",
                    $1, sym->type.ndims, $2.count, line_num);
                $$.place = strdup("?"); $$.type = make_type(TYPE_INT);
            } else {
                char *offset = emit_nd_offset(
                    (const char **)$2.places, $2.count,
                    sym->type.dims, sym->type.ndims);
                char *t = new_temp();
                emit("%s = %s[%s]", t, $1, offset);
                free(offset);
                $$.place = t; $$.type = make_type(TYPE_INT);
            }
            free($1);
            int i; for (i = 0; i < $2.count; i++) free($2.places[i]);
        }
    | ID '.' ID
        {
            Symbol *sym = sym_lookup($1);
            if (!sym) {
                fprintf(stderr,
                    "Error: variable '%s' no declarada (linia %d)\n", $1, line_num);
                $$.place = strdup("?"); $$.type = make_type(TYPE_INT);
            } else if (sym->type.base != TYPE_RECORD) {
                fprintf(stderr,
                    "Error: '%s' no es un registre (linia %d)\n", $1, line_num);
                $$.place = strdup("?"); $$.type = make_type(TYPE_INT);
            } else {
                RecordType  *rt = record_lookup(sym->type.record_name);
                RecordField *rf = rt ? record_find_field(rt, $3) : NULL;
                if (!rf) {
                    fprintf(stderr,
                        "Error: camp '%s' no existeix al registre '%s' (linia %d)\n",
                        $3, sym->type.record_name, line_num);
                    $$.place = strdup("?"); $$.type = make_type(TYPE_INT);
                } else {
                    char *t = new_temp();
                    emit("%s = %s.%s", t, $1, $3);
                    $$.place = t; $$.type = rf->type;
                }
            }
            free($1); free($3);
        }
    | ID '(' arg_list ')'
        {
            FuncDef *fd = func_lookup($1);
            if (!fd) {
                fprintf(stderr,
                    "Error: funcio '%s' no definida (linia %d)\n", $1, line_num);
                $$.place = strdup("?"); $$.type = make_type(TYPE_INT);
            } else if (fd->is_action) {
                fprintf(stderr,
                    "Error: '%s' es una accio, no pot usar-se en expressio (linia %d)\n",
                    $1, line_num);
                $$.place = strdup("?"); $$.type = make_type(TYPE_INT);
            } else if (fd->nparam != $3.count) {
                fprintf(stderr,
                    "Error: '%s' espera %d params, donats %d (linia %d)\n",
                    $1, fd->nparam, $3.count, line_num);
                $$.place = strdup("?"); $$.type = fd->ret_type;
            } else {
                char *t = emit_call(fd, (const char **)$3.places,
                                    $3.types, $3.count, 1 /*as expr*/);
                $$.place = t; $$.type = fd->ret_type;
            }
            free($1);
            int i; for (i = 0; i < $3.count; i++) free($3.places[i]);
        }
    ;

%%

void yyerror(const char *s) {
    fprintf(stderr, "Error sintactic (linia %d): %s\n", line_num, s);
}

int main(void) {
    scope_push();   /* global scope */
    yyparse();
    scope_pop();
    return 0;
}
