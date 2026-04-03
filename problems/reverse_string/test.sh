#!/usr/bin/env bash
cd "$1"
python3 -c "
from reverse_string import reverse_string
assert reverse_string('hello') == 'olleh', f'Expected \"olleh\", got \"{reverse_string(\"hello\")}\"'
assert reverse_string('') == '', 'Empty string should return empty'
assert reverse_string('a') == 'a', 'Single char should return itself'
assert reverse_string('abcdef') == 'fedcba', f'Expected \"fedcba\", got \"{reverse_string(\"abcdef\")}\"'
print('PASS: all reverse_string assertions passed')
"