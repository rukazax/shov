#!/usr/bin/env bash
# Публикация ВТОРОГО варианта озвучки (TeraTTS): zip + по-дорожно в релиз vN.2.
# Вариант 1 (теги vN.1) не трогается.
#   VOL=1 ./scripts/publish_audio2.sh
set -eu
cd "$(dirname "$0")/.."
VOL="${VOL:?укажи VOL=N}"
OUT="audio/out-t$VOL-teratts"
[ -d "$OUT" ] || { echo "нет каталога $OUT"; exit 1; }
tracks=$(ls "$OUT"/*.mp3 2>/dev/null | wc -l)
[ "$tracks" -eq 34 ] || { echo "дорожек $tracks, нужно 34 — публикация отменена"; exit 1; }

say() { printf '\n== %s\n' "$*"; }
TAG="v$VOL.2"
ZIP="dist/shov-tom$VOL-audio-teratts.zip"
ATTRIB='Text-to-speech powered by [TeraTTSv2 by TeraSpace](https://huggingface.co/TeraSpace/TeraTTSv2).'

say "дорожки тома $VOL (вариант 2)"
stats=$(python3 - "$OUT" <<'PY'
import glob, os, subprocess, sys
d = s = 0
for f in glob.glob(sys.argv[1] + "/*.mp3"):
    d += float(subprocess.run(["ffprobe", "-v", "quiet", "-show_entries", "format=duration",
                               "-of", "csv=p=0", f], capture_output=True, text=True).stdout.strip() or 0)
    s += os.path.getsize(f)
print(f"{d/3600:.1f} {s/2**20:.0f}")
PY
)
echo "длительность/вес: $stats"

say "zip"
mkdir -p dist
rm -f "$ZIP"
(cd "$OUT" && zip -q -9 "../../$ZIP" ./*.mp3)
ls -lh "$ZIP"

say "релиз $TAG"
set -a; . /etc/dsh/dsh-github.env; set +a
BODY="Второй вариант озвучки тома $VOL — локальный движок TeraTTSv2 (ONNX, CPU): четыре русских тембра, состояния речи, ударения; двигает темп и полутоны, поэтому персонажи различаются тембром, а не только манерой.

Первый вариант (edge-tts) — в релизе v$VOL.1, он не изменён.

$ATTRIB"
RID=$(python3 - "$TAG" "$BODY" "$VOL" <<'PYEOF'
import json, os, sys, urllib.request
tag, body, vol = sys.argv[1], sys.argv[2], sys.argv[3]
tok = os.environ["GITHUB_PERSONAL_ACCESS_TOKEN"]

def api(path, data=None, method=None):
    req = urllib.request.Request(
        "https://api.github.com" + path,
        data=json.dumps(data).encode() if data else None,
        headers={"Authorization": "Bearer " + tok, "Accept": "application/vnd.github+json"},
        method=method or ("POST" if data else "GET"))
    return json.load(urllib.request.urlopen(req))

rels = []
page = 1
while True:
    chunk = api(f"/repos/rukazax/shov/releases?per_page=100&page={page}")
    if not chunk:
        break
    rels += chunk
    page += 1
exist = [r for r in rels if r["tag_name"] == tag]
if exist:
    print(exist[0]["id"])
    sys.stderr.write("релиз уже есть, дозаливаем ассеты\n")
    raise SystemExit
rel = api("/repos/rukazax/shov/releases",
          {"tag_name": tag, "name": f"Том {vol} — аудио, вариант 2 (TeraTTS)",
           "body": body, "target_commitish": "main"})
print(rel["id"])
PYEOF
)
echo "release id: $RID"

say "ассеты"
upload() {
  local f="$1" name="$2"
  local code
  code=$(curl -sS -o /tmp/up-audio2.json -w '%{http_code}' -X POST \
    -H "Authorization: Bearer $GITHUB_PERSONAL_ACCESS_TOKEN" \
    -H "Content-Type: application/octet-stream" \
    --data-binary "@$f" \
    "https://uploads.github.com/repos/rukazax/shov/releases/$RID/assets?name=$name")
  echo "  $name → $code"
}
upload "$ZIP" "$(basename "$ZIP")"
if [ "${PER_TRACK:-1}" = "1" ]; then
  for f in "$OUT"/*.mp3; do
    b=$(basename "$f" .mp3)
    upload "$f" "shov-t$VOL-$b-tts2.mp3"
  done
fi

say "проверка ассетов"
curl -sS -H "Authorization: Bearer $GITHUB_PERSONAL_ACCESS_TOKEN" \
  "https://api.github.com/repos/rukazax/shov/releases/$RID/assets?per_page=100" |
  python3 -c "import sys,json; a=json.load(sys.stdin); print(' ассетов:', len(a)); [print(' ', x['name'], f\"{x['size']/2**20:.1f} МБ\", x['state']) for x in a[:4]]"
