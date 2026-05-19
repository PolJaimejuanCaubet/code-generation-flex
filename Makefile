CC      = gcc
CFLAGS  = -Wall -Wextra -g
TARGET  = compiler

SRCS    = parser.tab.c lex.yy.c symtab.c codegen.c

all: $(TARGET)

parser.tab.c parser.tab.h: parser.y
	bison -d -v parser.y

lex.yy.c: lexer.l parser.tab.h
	flex lexer.l

$(TARGET): $(SRCS)
	$(CC) $(CFLAGS) -o $@ $^

clean:
	rm -f $(TARGET) parser.tab.c parser.tab.h parser.output lex.yy.c

test: $(TARGET)
	@echo "=== Test 1: variables i assignacions ==="
	./$(TARGET) < tests/test1.txt
	@echo ""
	@echo "=== Test 2: if/else ==="
	./$(TARGET) < tests/test2.txt
	@echo ""
	@echo "=== Test 3: while i for ==="
	./$(TARGET) < tests/test3.txt
	@echo ""
	@echo "=== Test 4: repeat/until ==="
	./$(TARGET) < tests/test4.txt
	@echo ""
	@echo "=== Test 5: arrays ==="
	./$(TARGET) < tests/test5.txt
	@echo ""
	@echo "=== Test 6: ambits niats ==="
	./$(TARGET) < tests/test6.txt

.PHONY: all clean test
