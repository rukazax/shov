#!/usr/bin/env python3
"""f0 по ролям на одной и той же фразе — сторож кастинга варианта 2.

    /srv/apps/models/venv-teratts/bin/python f0_check.py hero bocman babka dasha

Одна фраза на всех, чтобы «кто ниже» доказывалось замером, а не разным текстом.
Внутри полосы тембра шаг 1,5–2 полутона, поэтому ниже 8 Гц разницы роли на слух
сливаются, даже если формально это разные пресеты.
"""
import sys
import tempfile
import wave

import numpy as np

import teratts_engine as te

PHRASE = "Проверка голоса. Сейчас будет короткая фраза, чтобы снять тембр."


def f0(path):
    with wave.open(path) as w:
        a = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).astype(np.float32) / 32768
        sr = w.getframerate()
    win, hop = int(sr * 0.04), int(sr * 0.02)
    lo, hi = int(sr / 400), int(sr / 60)
    vals = []
    for st in range(0, len(a) - win, hop):
        fr = a[st:st + win]
        if np.sqrt((fr ** 2).mean()) < 0.02:
            continue
        fr = fr - fr.mean()
        ac = np.correlate(fr, fr, "full")[win - 1:]
        if ac[0] <= 0:
            continue
        seg = ac[lo:hi]
        if not seg.size:
            continue
        vals.append(sr / (lo + int(np.argmax(seg))))
    return float(np.median(vals)) if vals else 0.0


def main(roles):
    print(f"{'роль':14s} {'тембр':8s} {'сдвиг':>6s} {'f0,Гц':>7s}")
    res = {}
    with tempfile.TemporaryDirectory() as td:
        for r in roles:
            vibe, st = te.ROLES.get(r, te.ROLES["narrator"])
            out = f"{td}/{r}.wav"
            te.synth(PHRASE, role=r, rate=0, pitch=0, emotion="calm", out=out)
            res[r] = f0(out)
            print(f"{r:14s} {vibe:8s} {st:+6.1f} {res[r]:7.0f}")
    print()
    if len(roles) >= 2:
        for i in range(len(roles)):
            for j in range(i + 1, len(roles)):
                a, b = roles[i], roles[j]
                d = abs(res[a] - res[b])
                verdict = "различимы" if d >= 8 else "СЛИПЛИСЬ"
                print(f"{a} vs {b}: Δ {d:.0f} Гц — {verdict}")
    return res


if __name__ == "__main__":
    main(sys.argv[1:] or ["hero", "bocman", "babka", "dasha"])
