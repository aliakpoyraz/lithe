#!/bin/bash
# Sitedeki sürüm satırlarını, sürüm notu bağlantısını ve şemadaki
# softwareVersion/datePublished alanlarını yeni sürüme çeker. release.sh
# sonunda çağırır; elle de çalışır:
#
#   ./scripts/site-version.sh 1.0.1             # tarih: bugün (UTC)
#   ./scripts/site-version.sh 1.0.1 2027-01-05
#
# İşaretler: <span data-version>, <time data-released datetime="…">,
# <a data-release-notes href="…/releases/tag/v…">, JSON-LD'de tek satırdaki
# "softwareVersion": "…", "datePublished": "…" ve llms.txt'teki "Latest version:".
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:?kullanım: scripts/site-version.sh <sürüm> [YYYY-AA-GG]}"
DATE="${2:-$(date -u +%Y-%m-%d)}"
[[ "$DATE" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || { echo "Tarih YYYY-AA-GG olmalı: $DATE"; exit 1; }

Y=${DATE:0:4}; M=$((10#${DATE:5:2})); D=$((10#${DATE:8:2}))
EN_SHORT=(Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec)
EN_LONG=(January February March April May June July August September October November December)
TR_LONG=(Ocak Şubat Mart Nisan Mayıs Haziran Temmuz Ağustos Eylül Ekim Kasım Aralık)
EN_DATE="$D ${EN_SHORT[M-1]} $Y"
TR_DATE="$D ${TR_LONG[M-1]} $Y"
LONG_DATE="$D ${EN_LONG[M-1]} $Y"

export VERSION DATE EN_DATE TR_DATE LONG_DATE

while IFS= read -r f; do
  if [[ "$f" == site/tr/* ]]; then LABEL="$TR_DATE"; else LABEL="$EN_DATE"; fi
  LABEL="$LABEL" perl -pi -e '
    s/(<span data-version>)[^<]*/$1$ENV{VERSION}/g;
    s/(<time data-released datetime=")[^"]*(">)[^<]*/$1$ENV{DATE}$2$ENV{LABEL}/g;
    s#(<a data-release-notes href="[^"]*/releases/tag/v)[^"]*#$1$ENV{VERSION}#g;
    s/("softwareVersion": ")[^"]*(", "datePublished": ")[^"]*/$1$ENV{VERSION}$2$ENV{DATE}/g;
    s#("releaseNotes": "[^"]*/releases/tag/v)[^"]*#$1$ENV{VERSION}#g;
  ' "$f"
done < <(grep -rlE 'data-version|data-released|softwareVersion' site --include='*.html')

perl -pi -e 's/^(- Latest version: )[^,]*, released [^(]*\(UTC\)/$1$ENV{VERSION}, released $ENV{LONG_DATE} (UTC)/' site/llms.txt

echo "Site: Lithe $VERSION, $EN_DATE / $TR_DATE"
