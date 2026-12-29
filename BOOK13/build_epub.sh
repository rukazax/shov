#!/usr/bin/env bash
# Собирает дистрибутив для читателей: EPUB + единый markdown.
# Запускать после правок глав; метаданные и обложка берутся из assets/.
set -eu
cd "$(dirname "$0")"

python3 build_book.py >/dev/null
mkdir -p ../dist

pandoc SHOV-tom13.md \
  -o ../dist/shov-tom13.epub \
  --toc --toc-depth=1 --split-level=1 \
  --metadata title="Шов. Книга тринадцатая: Сорок дней" \
  --metadata author="Константин Ерёмин" \
  --metadata lang=ru-RU \
  --metadata date="2026-12-29" \
  --epub-cover-image=../assets/cover-tom13.png

cp SHOV-tom13.md ../dist/shov-tom13.md
ls -lh ../dist
