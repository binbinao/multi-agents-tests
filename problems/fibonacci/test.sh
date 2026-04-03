#!/usr/bin/env bash
cd "$1"
python3 -c "
from fibonacci import fibonacci
assert fibonacci(0) == 0, f'fibonacci(0) should be 0, got {fibonacci(0)}'
assert fibonacci(1) == 1, f'fibonacci(1) should be 1, got {fibonacci(1)}'
assert fibonacci(5) == 5, f'fibonacci(5) should be 5, got {fibonacci(5)}'
assert fibonacci(10) == 55, f'fibonacci(10) should be 55, got {fibonacci(10)}'
assert fibonacci(20) == 6765, f'fibonacci(20) should be 6765, got {fibonacci(20)}'
print('PASS: all fibonacci assertions passed')
"