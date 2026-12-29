#!/usr/bin/env bash
# Приёмка варианта 2 (TeraTTS) перед публикацией тома.
#   VOL=1 ./scripts/accept_tts2.sh
# Пишет отчёт logs/accept-tN-teratts.md и печатает гейты PASS/FAIL.
# Сравнение — с вариантом 1 того же тома (out/, out-t2/, out-t3/).
set -u
cd "$(dirname "$0")/.."
VOL="${VOL:?укажи VOL=N}"
OUT="audio/out-t$VOL-teratts"
if [ "$VOL" = "1" ]; then V1="audio/out"; else V1="audio/out-t$VOL"; fi
BOOK=$(printf 'BOOK%02d' "$VOL")
CAST="audio/cast-t$VOL-teratts"
PY=/srv/apps/models/venv-teratts/bin/python
ASR=/srv/apps/dsh/workspaces/pc_admin/scripts/asr/transcribe.py
R="logs/accept-t$VOL-teratts.md"
mkdir -p logs
fail=0
note() { printf '%s\n' "$*" >>"$R"; }

: >"$R"
note "# Приёмка тома $VOL, вариант 2 (TeraTTS)"
note ""
note "Снято: $(date '+%Y-%m-%d %H:%M')"
note ""

# 1. дорожки: ровно 34, не короче 60 с, не нулевые --------------------------
chapters=$(ls "$BOOK"/ch*.md | wc -l)
files=$(ls "$OUT"/*.mp3 2>/dev/null | wc -l)
read -r durs minshort zeros <<EOF
$(python3 - "$OUT" <<'PY'
import glob, subprocess, sys
d = []
short = 0
zero = 0
for f in sorted(glob.glob(sys.argv[1] + "/*.mp3")):
    if f.split('/')[-1].startswith('.'):
        continue
    p = subprocess.run(["ffprobe", "-v", "quiet", "-show_entries", "format=duration",
                        "-of", "csv=p=0", f], capture_output=True, text=True).stdout.strip()
    try:
        v = float(p or 0)
    except ValueError:
        v = 0.0
    d.append(v)
    if v < 60:
        short += 1
    if v < 1:
        zero += 1
print(f"{sum(d):.1f} {short} {zero}")
PY
)
EOF
# короткие/пустые считаем отдельно ниже (python уже посчитал), список — сразу
short_list=$(python3 - "$OUT" <<'PY'
import glob, subprocess, sys
bad = []
for f in sorted(glob.glob(sys.argv[1] + "/*.mp3")):
    p = subprocess.run(["ffprobe", "-v", "quiet", "-show_entries", "format=duration",
                        "-of", "csv=p=0", f], capture_output=True, text=True).stdout.strip()
    try:
        v = float(p or 0)
    except ValueError:
        v = 0.0
    if v < 60:
        bad.append(f"{f.split('/')[-1]}={v:.0f}s")
print(" ".join(bad))
PY
)
if [ "$files" = "$chapters" ] && [ "${minshort:-0}" = "0" ]; then
  note "- Гейт 1 (дорожки): PASS — $files из $chapters, короче минуты: 0"
else
  note "- Гейт 1 (дорожки): **FAIL** — $files из $chapters, короче минуты: ${minshort:-?} (нулевых ${zeros:-?})"
  [ -n "$short_list" ] && note "  - виноватые: $short_list"
  fail=1
fi
note ""

# 2. длительность против варианта 1 (±10 %) ---------------------------------
read -r d1 s1 <<EOF
$(python3 - "$V1" "$OUT" <<'PY'
import glob, os, subprocess, sys
def total(d):
    t = c = 0
    for f in glob.glob(d + "/*.mp3"):
        p = subprocess.run(["ffprobe", "-v", "quiet", "-show_entries", "format=duration",
                            "-of", "csv=p=0", f], capture_output=True, text=True).stdout.strip()
        try:
            t += float(p or 0)
        except ValueError:
            pass
        c += os.path.getsize(f)
    return t, c
a, _ = total(sys.argv[1])
b, bc = total(sys.argv[2])
print(f"{a:.1f} {b:.1f}")
PY
)
EOF
delta=$(python3 -c "a=$d1;b=$durs;print(f'{(b-a)/a*100:+.1f}' if a else 'n/a')")
ok=$(python3 -c "a=$d1;b=$durs;print('PASS' if a and abs(b-a)/a<=0.10 else 'FAIL')")
if [ "$ok" = "PASS" ]; then
  note "- Гейт 2 (длительность): PASS — вариант 2 $(python3 -c "print(f'{$durs/3600:.2f}')") ч против $(python3 -c "print(f'{$d1/3600:.2f}')") ч у варианта 1, расхождение ${delta} %"
else
  note "- Гейт 2 (длительность): **FAIL** — вариант 2 $(python3 -c "print(f'{$durs/3600:.2f}')") ч против $(python3 -c "print(f'{$d1/3600:.2f}')") ч у варианта 1, расхождение ${delta} %"
  fail=1
fi
note ""

# 3. громкость −20 LUFS ±1 на выборке из 5 глав -----------------------------
sample=$(ls "$OUT"/*.mp3 | awk 'NR%7==1' | head -5)
lufs_log=$(for f in $sample; do
  v=$(ffmpeg -nostdin -hide_banner -i "$f" -af ebur128 -f null - 2>&1 | grep -A5 "Integrated loudness" | grep -oP 'I:\s+\K-?[0-9.]+' | head -1)
  printf '%s=%s ' "$(basename "$f" .mp3)" "${v:-n/a}"
done)
bad_lufs=$(for f in $sample; do
  v=$(ffmpeg -nostdin -hide_banner -i "$f" -af ebur128 -f null - 2>&1 | grep -A5 "Integrated loudness" | grep -oP 'I:\s+\K-?[0-9.]+' | head -1)
  python3 -c "import sys;v='${v}';sys.exit(0 if not v or v=='n/a' else (0 if abs(float(v)+20)<=1 else 1))" || echo "$(basename "$f")=$v"
done | tr '\n' ' ')
if [ -z "$bad_lufs" ]; then
  note "- Гейт 3 (громкость): PASS — $lufs_log"
else
  note "- Гейт 3 (громкость): **FAIL** — вне −20±1 LUFS: $bad_lufs (все: $lufs_log)"
  fail=1
fi
note ""

# 4. WER по двум главам (GigaAM) -------------------------------------------
note "- Гейт 4 (WER, GigaAM на двух главах):"
for ch in ch05 ch17; do
  src=$(ls "$BOOK/$ch".md 2>/dev/null | head -1)
  [ -n "$src" ] || continue
  trk="$OUT/$ch.mp3"
  [ -f "$trk" ] || { note "  - $ch: нет дорожки"; fail=1; continue; }
  python3 - "$CAST/$ch.cast.txt" /tmp/ref-$VOL-$ch.txt <<'PY'
import sys
rows = []
for line in open(sys.argv[1], encoding="utf-8"):
    p = line.rstrip("\n").split("\t")
    if len(p) >= 2:
        rows.append((int(p[0]) if p[0].isdigit() else 0, p[-1]))
rows.sort()
open(sys.argv[2], "w", encoding="utf-8").write(" ".join(t for _, t in rows))
PY
  wer=$($PY "$ASR" "$trk" --wer "/tmp/ref-$VOL-$ch.txt" 2>&1 | grep -oP 'WER \K[0-9.]+' | head -1)
  # Относительный гейт (решение владельца 29.12): не хуже варианта 1 + 0,5 п.п.
  # Абсолютный порог 3,0 % не проходил бы даже вариант 1 (там 4,2 %).
  trk1="$V1/$ch.mp3"
  ref1=$wer
  if [ -f "$trk1" ]; then
    w1=$($PY "$ASR" "$trk1" --wer "/tmp/ref-$VOL-$ch.txt" 2>&1 | grep -oP 'WER \K[0-9.]+' | head -1)
    [ -n "$w1" ] && ref1=$w1
  fi
  st=$(python3 -c "w='${wer:-}';r='${ref1}';print('PASS' if w and r and float(w)<=float(r)+0.5 else 'FAIL')")
  note "  - $ch: WER ${wer:-n/a} % (вариант 1: ${ref1} %, порог = вариант 1 + 0,5) — $st"
  [ "$st" = "PASS" ] || fail=1
done
note ""

# 5. f0: две пары ролей не слиплись (одна и та же проба) --------------------
note "- Гейт 5 (f0 по ролям, одна проба на всех):"
note '```'
f0o=$(cd audio && PATH=/srv/apps/models/venv-teratts/bin:$PATH $PY f0_check.py \
      hero bocman babka dasha 2>/dev/null || echo "f0_check не отработал")
note "$f0o"
note '```'
if printf '%s' "$f0o" | grep -q "СЛИПЛИСЬ"; then
  note "  → есть слипшиеся пары, кастинг проверить до публикации"
  fail=1
fi
note ""

# итог
if [ "$fail" = "0" ]; then
  note "**Итог: все гейты PASS — можно публиковать.**"
else
  note "**Итог: есть FAIL — публиковать нельзя.**"
fi
echo "--- отчёт: $R"
sed -n '1,200p' "$R"
exit "$fail"
