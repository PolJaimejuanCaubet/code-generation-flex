# Pràctica IV — Generació de codi intermedi

**Assignatura:** Processadors de Llenguatges — Curs 2025/26  
**Eines:** flex + bison (C)

---

## Ús

```bash
make                        # compila
make test                   # executa tots els jocs de proves
./compiler < programa.txt   # compila un fitxer
```

---

## Llenguatge implementat

### Estructura

Les definicions de registres, funcions i accions van **abans** de `program`. Dins de cada bloc `{ }` les declaracions precedeixen les sentències.

```
[record Nom { ... }]*
[function|action ...]*
program Nom { declaracions  sentències }
```

### Tipus

`int`, `real`, `char`, `bool` — amb coerció automàtica `int → real`.  
Arrays fins a 8 dimensions: `int [3][4][5] a;`  
Registres: `Point p;` (el tipus ha estat declarat prèviament amb `record`).

### Sentències

| Construcció | Sintaxi |
|-------------|---------|
| Assignació | `x = expr;` · `a[i][j] = expr;` · `p.camp = expr;` |
| Alternativa | `if (c) { } else { }` |
| Iteració | `while (c) { }` · `repeat { } until (c);` · `for (i=0; i<n; i=i+1) { }` |
| Switch | `switch (e) { case 1: ... break; default: ... }` |
| Retorn | `return expr;` · `return;` |
| Crida | `accio(args);` · `x = funcio(args);` |

### Funcions i accions

```
function int max(int a, int b) { if (a > b) { return a; } return b; }
action swap(int x, int y)      { int tmp; tmp=x; x=y; y=tmp; }
```

Suport per recursió. Verificació del nombre i tipus dels arguments en cada crida.

---

## Taula de símbols

| Capa | Estructura | Funció |
|------|-----------|--------|
| Variables | Pila d'àmbits (llista enllaçada per àmbit) | Visibilitat i *shadowing* |
| Registres | Llista global de `RecordType` | Camps i offsets |
| Funcions | Llista global de `FuncDef` | Paràmetres i tipus de retorn |

El lexer consulta la taula de registres i retorna `RECORD_TYPE_ID` per als noms de tipus coneguts, eliminant l'ambigüitat LALR(1) entre declaració de registre i sentència.

---

## Codi intermedi (3 adreces)

```
tN = literal / tM op tK / tM relop tK / ...   # expressions
x  = tN                                         # assignació
tN = p.camp  /  p.camp = tN                    # registres
tN = a[idx]  /  a[idx] = tN                    # arrays (offset Horner)
ifFalse tN goto L  /  goto L  /  L:            # control de flux
param tN  /  tN = call F, N  /  call F, N      # crida de funcions
return tN  /  return                            # retorn
begin_func/end_func  /  begin_action/end_action # delimitadors
```

**Offset d'arrays (Horner):** per `a[i][j][k]` amb dims `[D0][D1][D2]`:
```
t = i * D1 + j;   t = t * D2 + k;   result = a[t]
```

---

## Característiques opcionals

| # | Opcional | +Punts |
|---|----------|--------|
| 1 | Arrays N-dimensionals (fins a 8 dims) | +0.5 |
| 2 | Registres (tuples) | +0.5 |
| 3 | `switch/case/default` (niable) | +0.5 |
| 4 | Funcions i accions amb casament de paràmetres | +1.5 |

---

## Joc de proves

| Fitxer | Cobreix |
|--------|---------|
| `test1.txt` | Variables, assignació, coerció |
| `test2.txt` | `if/else` |
| `test3.txt` | `while`, `for` |
| `test4.txt` | `repeat/until` |
| `test5.txt` | Arrays 1D i 2D |
| `test6.txt` | Àmbits niats, *shadowing* |
| `test7.txt` | Arrays 3D i 4D *(op.1)* |
| `test8.txt` | `switch` anidat *(op.3)* |
| `test9.txt` | Registres `Point` i `Color` *(op.2)* |
| `test10.txt` | Funcions, accions, recursió *(op.4)* |
