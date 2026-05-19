%{
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "symtab.h"
#include "codegen.h"

extern int yylex(void);
extern int line_num;
void yyerror(const char *s);

static TypeInfo make_type(VarType base) {
    TypeInfo t;
    t.base  = base;
    t.ndims = 0;
    int i; for (i = 0; i < MAX_DIMS; i++) t.dims[i] = 0;
    return t;
}

/* Type compatibility: allow int<->real coercion */
static int types_compatible(TypeInfo a, TypeInfo b) {
    if (a.base == b.base) return 1;
    if ((a.base == TYPE_INT || a.base == TYPE_REAL) &&
        (b.base == TYPE_INT || b.base == TYPE_REAL)) return 1;
    return 0;
}

/*
 * Emit flat-offset computation for an N-dimensional array access.
 * Uses Horner's method:
 *   offset = idx[0]
 *   for i = 1..ndims-1:  offset = offset * dims[i] + idx[i]
 * Returns a new_temp() holding the final offset (caller must free).
 * Also frees all idx_places entries.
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
        free(offset);
        free(tmp1);
        offset = tmp2;
    }
    return offset;
}
%}

%union {
    int       ival;
    double    rval;
    char      cval;
    char     *sval;
    struct {
        char    *place;
        TypeInfo type;
    } expr;
    TypeInfo  tinfo;
    /* list of integer dimension sizes (for declarations) */
    struct {
        int count;
        int vals[MAX_DIMS];
    } dimlist;
    /* list of index expression temporaries (for accesses) */
    struct {
        int   count;
        char *places[MAX_DIMS];
    } idxlist;
}

%token <sval>  ID
%token <ival>  INT_LIT TRUE_LIT FALSE_LIT
%token <rval>  REAL_LIT
%token <cval>  CHAR_LIT

%token INT REAL CHAR BOOL
%token IF ELSE WHILE REPEAT UNTIL FOR PROGRAM
%token EQ NEQ LE GE AND OR

%type <expr>    expr
%type <tinfo>   type
%type <dimlist> dim_list
%type <idxlist> idx_list

/* Operator precedence (lowest to highest) */
%left OR
%left AND
%left EQ NEQ
%left '<' '>' LE GE
%left '+' '-'
%left '*' '/'
%right '!' UMINUS

%start program

%%

program
    : PROGRAM ID
        { scope_push(); printf("# Program: %s\n", $2); free($2); }
      block
        { scope_pop(); }
    ;

block
    : '{' { scope_push(); } decl_list stmt_list '}'
        { scope_pop(); }
    ;

decl_list
    : /* empty */
    | decl_list decl
    ;

/* -------- Declarations -------- */

/*
 * dim_list: one or more '[' INT ']' groups.
 * Collects dimension sizes into a dimlist struct.
 */
dim_list
    : '[' INT_LIT ']'
        {
            $$.count    = 1;
            $$.vals[0]  = $2;
        }
    | dim_list '[' INT_LIT ']'
        {
            $$ = $1;
            if ($$.count < MAX_DIMS)
                $$.vals[$$.count++] = $3;
            else
                fprintf(stderr, "Error: massa dimensions (max %d) (linia %d)\n",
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
            int i;
            for (i = 0; i < $2.count; i++) t.dims[i] = $2.vals[i];
            if (!sym_declare($3, t))
                fprintf(stderr, "Linia %d\n", line_num);
            /* print declaration comment */
            printf("    # array %s", $3);
            for (i = 0; i < $2.count; i++) printf("[%d]", $2.vals[i]);
            printf("\n");
            free($3);
        }
    ;

type
    : INT   { $$ = make_type(TYPE_INT);  }
    | REAL  { $$ = make_type(TYPE_REAL); }
    | CHAR  { $$ = make_type(TYPE_CHAR); }
    | BOOL  { $$ = make_type(TYPE_BOOL); }
    ;

stmt_list
    : /* empty */
    | stmt_list stmt
    ;

stmt
    : assignment_stmt
    | if_stmt
    | while_stmt
    | repeat_stmt
    | for_stmt
    | block
    | ';'
    ;

/* -------- Assignment -------- */

/*
 * idx_list: one or more '[' expr ']' groups for array indexing.
 * Collects the place of each index expression.
 */
idx_list
    : '[' expr ']'
        {
            $$.count      = 1;
            $$.places[0]  = $2.place;
        }
    | idx_list '[' expr ']'
        {
            $$ = $1;
            if ($$.count < MAX_DIMS)
                $$.places[$$.count++] = $3.place;
            else {
                fprintf(stderr, "Error: massa indexos (max %d) (linia %d)\n",
                        MAX_DIMS, line_num);
                free($3.place);
            }
        }
    ;

assignment_stmt
    : ID '=' expr ';'
        {
            Symbol *sym = sym_lookup($1);
            if (!sym) {
                fprintf(stderr, "Error semantic: variable '%s' no declarada (linia %d)\n",
                        $1, line_num);
            } else if (!types_compatible(sym->type, $3.type)) {
                fprintf(stderr, "Error semantic: tipus incompatibles en assignacio de '%s' (linia %d)\n",
                        $1, line_num);
            } else {
                char *src = $3.place;
                char *coerced = NULL;
                if (sym->type.base == TYPE_REAL && $3.type.base == TYPE_INT) {
                    coerced = new_temp();
                    emit("%s = (real) %s", coerced, $3.place);
                    src = coerced;
                }
                emit("%s = %s", $1, src);
                if (coerced) free(coerced);
            }
            free($1);
            if ($3.place) free($3.place);
        }
    | ID idx_list '=' expr ';'
        {
            Symbol *sym = sym_lookup($1);
            if (!sym) {
                fprintf(stderr, "Error semantic: variable '%s' no declarada (linia %d)\n",
                        $1, line_num);
            } else if (sym->type.base != TYPE_ARRAY) {
                fprintf(stderr, "Error semantic: '%s' no es un array (linia %d)\n",
                        $1, line_num);
            } else if (sym->type.ndims != $2.count) {
                fprintf(stderr, "Error semantic: '%s' te %d dimensions, s'han donat %d (linia %d)\n",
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
    ;

/* -------- If / If-else -------- */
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
/*
   for (ID = init; cond; ID = step) body
     ID = init
   Lstart:
     [step expr computed here — re-evaluated each iteration]
     ifFalse cond goto Lend
     body
     ID = step_result
     goto Lstart
   Lend:
*/
for_stmt
    : FOR '(' ID '=' expr ';'
        {
            Symbol *sym = sym_lookup($3);
            if (!sym)
                fprintf(stderr, "Error semantic: variable '%s' no declarada (linia %d)\n",
                        $3, line_num);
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
            if (sym)
                emit("%s = %s", $10, $12.place);
            if ($12.place) free($12.place);
            free($10);
            free($3);
            emit("goto %s", $<sval>7);
            free($<sval>7);
            emit_label($<sval>14);
            free($<sval>14);
        }
    ;

/* -------- Expressions -------- */
expr
    : expr '+' expr
        {
            TypeInfo rt = (($1.type.base == TYPE_REAL || $3.type.base == TYPE_REAL)
                           ? make_type(TYPE_REAL) : make_type(TYPE_INT));
            char *t = new_temp();
            emit("%s = %s + %s", t, $1.place, $3.place);
            free($1.place); free($3.place);
            $$.place = t; $$.type = rt;
        }
    | expr '-' expr
        {
            TypeInfo rt = (($1.type.base == TYPE_REAL || $3.type.base == TYPE_REAL)
                           ? make_type(TYPE_REAL) : make_type(TYPE_INT));
            char *t = new_temp();
            emit("%s = %s - %s", t, $1.place, $3.place);
            free($1.place); free($3.place);
            $$.place = t; $$.type = rt;
        }
    | expr '*' expr
        {
            TypeInfo rt = (($1.type.base == TYPE_REAL || $3.type.base == TYPE_REAL)
                           ? make_type(TYPE_REAL) : make_type(TYPE_INT));
            char *t = new_temp();
            emit("%s = %s * %s", t, $1.place, $3.place);
            free($1.place); free($3.place);
            $$.place = t; $$.type = rt;
        }
    | expr '/' expr
        {
            TypeInfo rt = (($1.type.base == TYPE_REAL || $3.type.base == TYPE_REAL)
                           ? make_type(TYPE_REAL) : make_type(TYPE_INT));
            char *t = new_temp();
            emit("%s = %s / %s", t, $1.place, $3.place);
            free($1.place); free($3.place);
            $$.place = t; $$.type = rt;
        }
    | expr AND expr
        {
            if ($1.type.base != TYPE_BOOL || $3.type.base != TYPE_BOOL)
                fprintf(stderr, "Error semantic: && requereix operands bool (linia %d)\n", line_num);
            char *t = new_temp();
            emit("%s = %s && %s", t, $1.place, $3.place);
            free($1.place); free($3.place);
            $$.place = t; $$.type = make_type(TYPE_BOOL);
        }
    | expr OR expr
        {
            if ($1.type.base != TYPE_BOOL || $3.type.base != TYPE_BOOL)
                fprintf(stderr, "Error semantic: || requereix operands bool (linia %d)\n", line_num);
            char *t = new_temp();
            emit("%s = %s || %s", t, $1.place, $3.place);
            free($1.place); free($3.place);
            $$.place = t; $$.type = make_type(TYPE_BOOL);
        }
    | '!' expr
        {
            if ($2.type.base != TYPE_BOOL)
                fprintf(stderr, "Error semantic: ! requereix operand bool (linia %d)\n", line_num);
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
                fprintf(stderr, "Error semantic: variable '%s' no declarada (linia %d)\n",
                        $1, line_num);
                $$.place = strdup($1);
                $$.type  = make_type(TYPE_INT);
            } else {
                $$.place = strdup($1);
                $$.type  = sym->type;
            }
            free($1);
        }
    | ID idx_list
        {
            Symbol *sym = sym_lookup($1);
            if (!sym) {
                fprintf(stderr, "Error semantic: variable '%s' no declarada (linia %d)\n",
                        $1, line_num);
                $$.place = strdup("?"); $$.type = make_type(TYPE_INT);
            } else if (sym->type.base != TYPE_ARRAY) {
                fprintf(stderr, "Error semantic: '%s' no es un array (linia %d)\n",
                        $1, line_num);
                $$.place = strdup("?"); $$.type = make_type(TYPE_INT);
            } else if (sym->type.ndims != $2.count) {
                fprintf(stderr, "Error semantic: '%s' te %d dimensions, s'han donat %d (linia %d)\n",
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
