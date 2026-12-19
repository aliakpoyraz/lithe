#!/bin/bash
# Sitemap'teki adresleri IndexNow'a bildirir (Bing ve IndexNow'u kullanan diğer
# arama motorları). Site yayına alındıktan SONRA çalıştır: anahtar dosyası
# https://lithe.aliakpoyraz.com/<anahtar>.txt adresinde açılabilmeli.
#
#   ./scripts/indexnow.sh                 # sitemap'teki tüm adresler
#   ./scripts/indexnow.sh <url> [<url>…]  # yalnız verilenler
set -euo pipefail
cd "$(dirname "$0")/.."

HOST=lithe.aliakpoyraz.com
KEY_FILE=$(find site -maxdepth 1 -name '*.txt' | grep -E '/[0-9a-f]{32}\.txt$' | head -1)
[ -n "$KEY_FILE" ] || { echo "site/ içinde IndexNow anahtar dosyası yok."; exit 1; }
KEY=$(basename "$KEY_FILE" .txt)

curl -fsS -o /dev/null "https://$HOST/$KEY.txt" \
  || { echo "https://$HOST/$KEY.txt açılmıyor; önce siteyi yayına al."; exit 1; }

if [ $# -gt 0 ]; then
  URLS=("$@")
else
  URLS=()
  while IFS= read -r u; do URLS+=("$u"); done < <(grep -o '<loc>[^<]*' site/sitemap.xml | sed 's/<loc>//')
fi
LIST=$(printf '"%s",' "${URLS[@]}")

curl -sS -o /dev/null -w "IndexNow: ${#URLS[@]} adres, HTTP %{http_code}\n" \
  -X POST https://api.indexnow.org/indexnow \
  -H 'Content-Type: application/json; charset=utf-8' \
  --data "{\"host\":\"$HOST\",\"key\":\"$KEY\",\"keyLocation\":\"https://$HOST/$KEY.txt\",\"urlList\":[${LIST%,}]}"
