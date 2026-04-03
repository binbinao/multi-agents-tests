#!/usr/bin/env bash
cd "$1"
python3 -c "
from fizzbuzz import fizzbuzz
r = fizzbuzz(15)
assert isinstance(r, list), f'Expected list, got {type(r)}'
assert len(r) == 15, f'Expected 15 items, got {len(r)}'
assert r[0] == '1', f'fizzbuzz(15)[0] should be \"1\", got \"{r[0]}\"'
assert r[2] == 'Fizz', f'fizzbuzz(15)[2] should be \"Fizz\", got \"{r[2]}\"'
assert r[4] == 'Buzz', f'fizzbuzz(15)[4] should be \"Buzz\", got \"{r[4]}\"'
assert r[14] == 'FizzBuzz', f'fizzbuzz(15)[14] should be \"FizzBuzz\", got \"{r[14]}\"'
assert r[6] == '7', f'fizzbuzz(15)[6] should be \"7\", got \"{r[6]}\"'
print('PASS: all fizzbuzz assertions passed')
"