#!/bin/bash
# Sparkle'ın okuduğu appcast.xml'i standart çıktıya yazar. release.sh çağırır:
#
#   ./scripts/appcast.sh 1.0.1 dist/Lithe-1.0.1.zip > dist/appcast.xml
#
# Tek öğe yeter: Sparkle yalnız en yenisine bakar ve her sürüm kendi
# appcast'ini yükler. Derleme numarası paketin içinden okunur (Sparkle onu
# karşılaştırır); imza anahtar zincirindeki "lithe" hesabındaki EdDSA anahtarıyla
# atılır. release-notes/<sürüm>.html varsa güncelleme penceresinde o gösterilir,
# yoksa GitHub'daki sürüm sayfası.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:?kullanım: scripts/appcast.sh <sürüm> <zip>}"
ZIP="${2:?kullanım: scripts/appcast.sh <sürüm> <zip>}"
REPO="https://github.com/aliakpoyraz/lithe"
SIGN_UPDATE="build/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update"
[ -x "$SIGN_UPDATE" ] || { echo "sign_update yok: önce derle (Sparkle paketi çözülmeli)." >&2; exit 1; }

PLIST="dist/Lithe.app/Contents/Info.plist"
BUILD=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$PLIST")
SHORT=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$PLIST")
MIN_OS=$(/usr/libexec/PlistBuddy -c "Print :LSMinimumSystemVersion" "$PLIST")
if [ "$SHORT" != "$VERSION" ]; then
  echo "Paket kendine $SHORT diyor, istenen $VERSION." >&2
  exit 1
fi

# Çıktı: sparkle:edSignature="…" length="…"
SIGNATURE=$("$SIGN_UPDATE" --account lithe "$ZIP")
case "$SIGNATURE" in
  *edSignature=*length=*) ;;
  *) echo "sign_update beklenmeyen çıktı verdi: $SIGNATURE" >&2; exit 1 ;;
esac
PUB_DATE=$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")

NOTES_FILE="release-notes/$VERSION.html"
if [ -f "$NOTES_FILE" ]; then
  NOTES="      <description><![CDATA[
$(cat "$NOTES_FILE")
      ]]></description>"
else
  NOTES="      <sparkle:releaseNotesLink>$REPO/releases/tag/v$VERSION</sparkle:releaseNotesLink>"
fi

cat <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Lithe</title>
    <link>$REPO</link>
    <item>
      <title>Lithe $VERSION</title>
      <pubDate>$PUB_DATE</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$MIN_OS</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>$REPO/releases/tag/v$VERSION</sparkle:fullReleaseNotesLink>
$NOTES
      <enclosure url="$REPO/releases/download/v$VERSION/Lithe-$VERSION.zip" type="application/octet-stream" $SIGNATURE/>
    </item>
  </channel>
</rss>
XML
