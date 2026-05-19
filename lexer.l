%{
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "symtab.h"
#include "parser.tab.h"

int line_num = 1;
%}

%option noyywrap

DIGIT       [0-9]
LETTER      [a-zA-Z_]
ID          {LETTER}({LETTER}|{DIGIT})*
INT_LIT     {DIGIT}+
REAL_LIT    {DIGIT}+\.{DIGIT}+
CHAR_LIT    \'([^\'\\]|\\.)\'

%%

[ \t\r]+        { /* skip whitespace */ }
\n              { line_num++; }
"//"[^\n]*      { /* single-line comment */ }
"/*"            {
                    int c;
                    while ((c = input()) != EOF) {
                        if (c == '\n') line_num++;
                        if (c == '*' && (c = input()) == '/') break;
                    }
                }

"int"           { return INT; }
"real"          { return REAL; }
"char"          { return CHAR; }
"bool"          { return BOOL; }
"true"          { yylval.ival = 1; return TRUE_LIT; }
"false"         { yylval.ival = 0; return FALSE_LIT; }
"if"            { return IF; }
"else"          { return ELSE; }
"while"         { return WHILE; }
"repeat"        { return REPEAT; }
"until"         { return UNTIL; }
"for"           { return FOR; }
"program"       { return PROGRAM; }
"switch"        { return SWITCH; }
"case"          { return CASE; }
"default"       { return DEFAULT; }
"break"         { return BREAK; }
"function"      { return FUNCTION; }
"action"        { return ACTION; }
"return"        { return RETURN; }
"record"        { return RECORD; }

{ID}            {
                    yylval.sval = strdup(yytext);
                    if (record_lookup(yytext)) return RECORD_TYPE_ID;
                    return ID;
                }
{INT_LIT}       { yylval.ival = atoi(yytext); return INT_LIT; }
{REAL_LIT}      { yylval.rval = atof(yytext); return REAL_LIT; }
{CHAR_LIT}      { yylval.cval = yytext[1]; return CHAR_LIT; }

"+"             { return '+'; }
"-"             { return '-'; }
"*"             { return '*'; }
"/"             { return '/'; }
"="             { return '='; }
"=="            { return EQ; }
"!="            { return NEQ; }
"<="            { return LE; }
">="            { return GE; }
"<"             { return '<'; }
">"             { return '>'; }
"&&"            { return AND; }
"||"            { return OR; }
"!"             { return '!'; }
"("             { return '('; }
")"             { return ')'; }
"{"             { return '{'; }
"}"             { return '}'; }
"["             { return '['; }
"]"             { return ']'; }
";"             { return ';'; }
","             { return ','; }
":"             { return ':'; }
"."             { return '.'; }

.               { fprintf(stderr, "Error lexic: caracter inesperat '%s' linia %d\n", yytext, line_num); }

%%
