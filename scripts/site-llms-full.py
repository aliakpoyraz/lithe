#!/usr/bin/env python3
"""Builds site/llms-full.txt from README.md and docs/how-it-works.md.

Run it after either file changes:  python3 scripts/site-llms-full.py
"""
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO = 'https://github.com/aliakpoyraz/lithe/blob/main/'
SITE = 'https://lithe.aliakpoyraz.com/'


def read(path):
    with open(os.path.join(ROOT, path), encoding='utf-8') as f:
        return f.read()


def section(text, start, stop):
    """Lines from the heading `start` up to, not including, the heading `stop`."""
    begin = text.index('\n' + start + '\n') + 1
    end = text.index('\n' + stop + '\n', begin) if stop else len(text)
    return text[begin:end]


def clean(md, base):
    md = re.sub(r'<table>.*?</table>', '', md, flags=re.S)
    md = re.sub(r'<p align="center">.*?</p>', '', md, flags=re.S)
    md = re.sub(r'<summary><b>(.*?)</b></summary>', r'### \1', md)
    md = re.sub(r'</?(details|br|kbd|sub|b|i)>', '', md)
    # Relative links become absolute, so the file stands on its own.
    md = re.sub(r'\]\((?!https?://|#)([^)]+)\)', lambda m: '](' + base + m.group(1) + ')', md)
    md = md.replace(REPO + '../', REPO)
    md = re.sub(r'\n{3,}', '\n\n', md)
    return md.strip() + '\n'


readme = read('README.md')
how = read('docs/how-it-works.md')
llms = read('site/llms.txt')
summary = next(line for line in llms.splitlines() if line.startswith('> '))

parts = [
    '# Lithe for Mac: full text\n',
    summary + '\n',
    f'Built from README.md and docs/how-it-works.md in {REPO.rsplit("/blob/", 1)[0]}. '
    f'Website: {SITE} · Docs: {SITE}docs/ · Guides: {SITE}guides/\n',
    clean(section(readme, '## Why Lithe', '## How it works'), REPO),
    '# How Lithe works\n',
    clean(how[how.index('\n## ', how.index('\n---\n')) + 1:], REPO + 'docs/'),
]

with open(os.path.join(ROOT, 'site/llms-full.txt'), 'w', encoding='utf-8') as f:
    f.write('\n'.join(parts))
print('site/llms-full.txt')
