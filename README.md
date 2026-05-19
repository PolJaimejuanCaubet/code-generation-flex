# Pràctica IV — Anàlisi semàntica i generació de codi intermedi

**Assignatura:** Processadors de Llenguatges — Curs 2025/26  
**Eines:** flex + bison (C)

---

## Compilació i ús

```bash
make          # genera l'executable 'compiler'
make test     # executa tots els jocs de proves
make clean    # elimina fitxers generats
```

Entrada per stdin, codi intermedi per stdout, errors per stderr:

```bash
./compiler < programa.txt
./compiler < programa.txt > sortida.3ac
```

---

## Descripció del llenguatge implementat

### Estructura general

Un programa té la forma:

```
program NOM {
    declaracions
    sentències
}
```

Els blocs `{ }` creen nous àmbits. Les declaracions han d'anar **abans** de les sentències dins de cada bloc (estil Pascal).

### Tipus bàsics

| Tipus   | Exemples de literals       |
|---------|---------------------------|
| `int`   | `0`, `42`, `-7`           |
| `real`  | `3.14`, `0.5`             |
| `char`  | `'a'`, `'\n'`             |
| `bool`  | `true`, `false`           |

### Tipus estructurats — Arrays (característica opcional 1)

Arrays de **N dimensions** (fins a 8), declarats com:

```
int [10] v;           // 1D
int [3][4] m;         // 2D
int [2][3][4] cub;    // 3D
int [2][2][2][2] h;   // 4D
```

Accés amb el mateix nombre de parèntesis que dimensions:

```
v[i] = 5;
m[i][j] = m[i][j] + 1;
cub[i][j][k] = 0;
```

### Expressions

Operadors aritmètics: `+`, `-`, `*`, `/`, `-` (unari)  
Operadors relacionals: `==`, `!=`, `<`, `>`, `<=`, `>=`  
Operadors lògics: `&&`, `||`, `!`  
Conversió automàtica `int → real` en assignacions i operacions mixtes.

### Estructures algorísmiques

**Assignació:**
```
x = expr;
```

**Composició alternativa:**
```
if (cond) { ... }
if (cond) { ... } else { ... }
```

**Iteració while:**
```
while (cond) { ... }
```

**Iteració repeat/until:**
```
repeat { ... } until (cond);
```

**Iteració for:**
```
for (i = init; cond; i = step) { ... }
```

### Àmbits i visibilitat

- Cada bloc `{ }` obre un nou àmbit.
- Les variables d'un àmbit interior poden tapar (*shadow*) variables homònimes d'àmbits exteriors.
- Una variable és visible des del bloc on es declara fins al final del seu bloc, incloent-hi blocs interiors.

### Comentaris

```
// comentari d'una línia
/* comentari
   multilínia */
```

---

## Implementació de la taula de símbols

La taula de símbols s'implementa com una **pila d'àmbits** (*scope stack*):

- Cada àmbit és una llista enllaçada de símbols (`Symbol`).
- En obrir un bloc (`{`) s'empeny un nou àmbit (`scope_push`); en tancar-lo (`}`) s'elimina (`scope_pop`) alliberant tota la memòria dels símbols locals.
- La cerca (`sym_lookup`) recorre la pila des de l'àmbit actual cap al global, retornant el primer símbol trobat → implementa la semàntica de *shadowing*.
- La cerca local (`sym_lookup_local`) comprova únicament l'àmbit actual → detecta redeclaracions.

Cada símbol emmagatzema:
- `name` — identificador
- `type` — `TypeInfo`: tipus base (`int/real/char/bool/array`) + nombre de dimensions + mida de cada dimensió
- `scope_level` — nivell d'anidament (informatiu)

**Comprovacions semàntiques realitzades:**
- Variable no declarada en ús o assignació.
- Redeclaració de variable en el mateix àmbit.
- Tipus incompatibles en assignació (amb coerció automàtica `int → real`).
- Ús de `&&`, `||`, `!` amb operands no `bool`.
- Accés a array sobre variable no array.
- Nombre d'índexs diferent del nombre de dimensions de l'array.

---

## Codi intermedi generat (3 adreces)

El format de sortida és **codi de 3 adreces** (3AC), amb temporals `tN` i etiquetes `LN`.

### Assignació i expressions

```
tN = valor_literal
tN = tM op tK          # op ∈ {+, -, *, /}
tN = tM relop tK       # relop ∈ {==, !=, <, >, <=, >=}
tN = tM logop tK       # logop ∈ {&&, ||}
tN = ! tM
tN = - tM
tN = (real) tM         # coerció int → real
x  = tN                # assignació a variable
```

### Arrays — accés N-dimensional (mètode de Horner)

Per a `a[i0][i1]...[in-1]` amb dimensions `[d0][d1]...[dn-1]`, l'offset pla es calcula com:

```
offset = i0
offset = offset * d1 + i1
offset = offset * d2 + i2
...
```

Exemple per `m[i][j]` amb `m[3][4]`:
```
tN   = i * 4
tN+1 = tN + j
tN+2 = m[tN+1]          # lectura
m[tN+1] = tK            # escriptura
```

### Control de flux

**if/else:**
```
    ifFalse cond goto Lfalse
    <cos true>
    goto Lend
Lfalse:
    <cos false>
Lend:
```

**while:**
```
Lstart:
    ifFalse cond goto Lend
    <cos>
    goto Lstart
Lend:
```

**repeat/until:**
```
Lstart:
    <cos>
    ifFalse cond goto Lstart
```

**for** (`for (v=init; cond; v=step)`):
```
    v = init
Lstart:
    <avaluació de step>
    ifFalse cond goto Lend
    <cos>
    v = <resultat step>
    goto Lstart
Lend:
```

---

## Característiques opcionals implementades

### Opcional 1 — Arrays N-dimensionals

S'ha generalitzat el tipus array per suportar **qualsevol nombre de dimensions** (fins a `MAX_DIMS = 8`).

- `TypeInfo` emmagatzema `ndims` i `dims[MAX_DIMS]` en lloc de camps `dim1`/`dim2` fixos.
- La gramàtica usa regles recursives `dim_list` (declaració) i `idx_list` (accés) que accepten qualsevol nombre de `[...]`.
- El càlcul d'offset utilitza el **mètode de Horner**, que minimitza el nombre d'operacions i temporals generats.
- Es comprova en temps de compilació que el nombre d'índexs coincideixi amb el nombre de dimensions declarades.

---

## Joc de proves

| Fitxer          | Cobreix                                              |
|-----------------|------------------------------------------------------|
| `tests/test1.txt` | Variables bàsiques, assignació, expressions, coerció `int→real` |
| `tests/test2.txt` | `if/else`, operadors relacionals                    |
| `tests/test3.txt` | `while`, `for`                                      |
| `tests/test4.txt` | `repeat/until`, factorial                           |
| `tests/test5.txt` | Arrays 1D i 2D, doble bucle                         |
| `tests/test6.txt` | Àmbits niats, *shadowing* de variables              |
| `tests/test7.txt` | Arrays 3D i 4D (opcional 1)                         |

---

## Fitxers del projecte

| Fitxer        | Descripció                                      |
|---------------|-------------------------------------------------|
| `lexer.l`     | Especificació flex: tokens del llenguatge       |
| `parser.y`    | Gramàtica bison + accions semàntiques + codi 3AC|
| `symtab.h/c`  | Taula de símbols (pila d'àmbits)                |
| `codegen.h/c` | Generadors de temporals, etiquetes i `emit()`   |
| `Makefile`    | Compilació i execució de proves                 |
| `tests/`      | Jocs de proves                                  |
