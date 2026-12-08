"""Bazarr post-processing for forced subtitles.

1. Rejects full subtitles that arrive labelled as forced. Real forced subtitles
   carry only the foreign-language lines (a few KB). A *.forced.srt above the
   size limit is moved out of the library and blacklisted so Bazarr does not
   download it again.
2. Merges the forced lines (scenes in another language) into the full
   subtitle of the same language, so one track translates everything. Lines
   the full subtitle already covers are skipped and "_" or "(speaking ...)"
   placeholders are replaced. Running it twice changes nothing.

Works for any subtitle language: the language is read from the file name,
such as Episode.fr.forced.srt beside Episode.fr.srt.

Bazarr calls it as:
    python3 /config/forced_guard.py {{subtitles}} {{provider}} {{subtitle_id}} {{series_id}} {{episode_id}}
To merge by hand:
    python3 forced_guard.py --merge <video folder> [<video folder> ...]
"""
import re
import shutil
import sqlite3
import sys
from datetime import datetime
from pathlib import Path

MAX_FORCED_BYTES = 15_000
# Below this many known words there is too little text to tell languages apart, so no line is removed.
MIN_VOCAB = 300
REJECT_DIR = Path("/config/rejected_forced")
DB_PATH = "/config/db/bazarr.db"
TIME = re.compile(r"(\d+):(\d+):(\d+)[,.](\d+)\s*-->\s*(\d+):(\d+):(\d+)[,.](\d+)")
PLACEHOLDER = re.compile(r"^[\s_\-.…—]*$|^[(\[]\s*(speaking|speaks|in|chanting|shouting)\b[^)\]]*[)\]]$", re.I)
TAGS = re.compile(r"<[^>]+>|\{[^}]*\}")
WORD = re.compile(r"[^\W\d_]+(?:'[^\W\d_]+)*")
SUB_NAME = re.compile(r"\.([a-z]{2,3})(?:\.(forced|hi|sdh))?\.srt$", re.I)


def blacklist(lang, provider, subs_id, series_id, episode_id):
    """Record the subtitle in Bazarr's blacklist so later searches skip it."""
    with sqlite3.connect(DB_PATH, timeout=30) as db:
        db.execute(
            "INSERT INTO table_blacklist (language, provider, sonarr_episode_id, sonarr_series_id, subs_id, timestamp) "
            "VALUES (?, ?, ?, ?, ?, ?)",
            (f"{lang}:forced", provider, int(episode_id), int(series_id), subs_id, datetime.now().isoformat(sep=" ")),
        )


def read_srt(path):
    """Return a list of (start, end, text) with times in milliseconds."""
    text = Path(path).read_bytes().decode("utf-8-sig", errors="replace").replace("\r", "")
    cues = []
    for block in re.split(r"\n\s*\n", text):
        lines = block.strip().split("\n")
        for i, line in enumerate(lines):
            m = TIME.search(line)
            if m:
                h1, m1, s1, f1, h2, m2, s2, f2 = (int(x) for x in m.groups())
                start = ((h1 * 60 + m1) * 60 + s1) * 1000 + f1
                end = ((h2 * 60 + m2) * 60 + s2) * 1000 + f2
                body = "\n".join(lines[i + 1:]).strip()
                if body:
                    cues.append((start, end, body))
                break
    return cues


def stamp(ms):
    return f"{ms // 3600000:02}:{ms // 60000 % 60:02}:{ms // 1000 % 60:02},{ms % 1000:03}"


def write_srt(path, cues):
    out = "\n".join(f"{i}\n{stamp(a)} --> {stamp(b)}\n{t}\n" for i, (a, b, t) in enumerate(cues, 1))
    Path(path).write_text(out, encoding="utf-8")


def is_placeholder(text):
    return bool(PLACEHOLDER.match(" ".join(TAGS.sub("", text).split())))


def overlap(a, b, c, d):
    return max(0, min(b, d) - max(a, c))


def words(text):
    return set(WORD.findall(TAGS.sub("", text).lower()))


_VOCAB = {}


def vocabulary(series_root, lang, min_files=6):
    """Words used in at least min_files of the series' subtitles in lang: everyday words and recurring names."""
    key = (str(series_root), lang)
    if key not in _VOCAB:
        seen = {}
        for p in Path(series_root).glob(f"*/*.{lang}*.srt"):
            if ".forced." in p.name:
                continue
            for w in words(p.read_bytes().decode("utf-8-sig", errors="replace")):
                seen[w] = seen.get(w, 0) + 1
        _VOCAB[key] = {w for w, n in seen.items() if n >= min_files}
    return _VOCAB[key]


def is_foreign(line, vocab):
    """True for a line written out in the foreign language: most of its words are not in the vocabulary."""
    plain = TAGS.sub("", line).strip()
    if plain[:1] in "([":
        return False
    ws = [w for w in WORD.findall(plain.lower()) if len(w) > 1]
    return bool(ws) and sum(w not in vocab for w in ws) >= 0.6 * len(ws)


def strip_foreign(text, vocab):
    """Drop foreign lines from a cue, keeping any line in the subtitle's own language."""
    return "\n".join(l for l in text.split("\n") if not is_foreign(l, vocab)).strip()


def clash_share(forced, real):
    """Share of forced cues that sit on other dialogue with unrelated text (a sign of bad timing)."""
    clashes = 0
    lines = [(a, b, t) for a, b, t in forced if not is_placeholder(t)]
    for a, b, t in lines:
        hits = [u for c, d, u in real if overlap(a, b, c, d) >= 0.3 * max(1, b - a)]
        if hits and not any(len(words(t) & words(u)) >= max(1, len(words(t)) // 2) for u in hits):
            clashes += 1
    return clashes / max(1, len(lines))


def timing_looks_right(forced, real, max_clash):
    """True when the forced cues fit the full subtitle as they are and no other timing fits clearly better."""
    here = clash_share(forced, real)
    if here > max_clash:
        return False
    for scale in (1.0, 25 / (24000 / 1001), (24000 / 1001) / 25):
        for shift in range(-60000, 60001, 1000):
            if scale == 1.0 and abs(shift) < 2000:
                continue
            moved = [(int(a * scale) + shift, int(b * scale) + shift, t) for a, b, t in forced]
            if clash_share(moved, real) < here - 0.15:
                return False
    return True


def merge(forced_path, full_path, lang, max_clash=None):
    """Merge forced cues into the full subtitle. Returns the number of lines added.

    With max_clash set, nothing is merged when more forced cues than that share
    land on unrelated dialogue; returns -1 in that case. Removing a
    foreign line can uncover room for another translation, so the merge repeats
    until nothing changes.
    """
    total = _merge_once(forced_path, full_path, lang, max_clash)
    if total <= 0:
        return total
    for _ in range(3):
        n = _merge_once(forced_path, full_path, lang, None)
        if n <= 0:
            break
        total += n
    return total


def _merge_once(forced_path, full_path, lang, max_clash):
    full = read_srt(full_path)
    forced = read_srt(forced_path)
    vocab = vocabulary(Path(full_path).parent.parent, lang)
    # Each cue keeps its full text, plus the part in the subtitle's own language used for matching.
    translations = {t for _, _, t in forced}
    keep_own = (lambda t: strip_foreign(t, vocab)) if len(vocab) >= MIN_VOCAB else (lambda t: t)
    cues = [(a, b, t, t if t in translations else "" if is_placeholder(t) else keep_own(t))
            for a, b, t in full]
    real = [(a, b, e) for a, b, _, e in cues if e]
    if max_clash is not None and not timing_looks_right(forced, real, max_clash):
        return -1
    added = []
    for a, b, t in forced:
        if is_placeholder(t):
            continue
        hits = [e for c, d, e in real if overlap(a, b, c, d) > 0]
        covered = sum(overlap(a, b, c, d) for c, d, t2, e in cues if e and e == t2)
        same = any(len(words(t) & words(e)) >= max(1, len(words(t)) // 2) for e in hits)
        if not same and covered < 0.3 * max(1, b - a):
            added.append((a, b, t))
    if not added:
        return 0
    kept = []
    for a, b, t, e in cues:
        if any(overlap(a, b, c, d) > 0 for c, d, _ in added) and e != t:
            if e:
                kept.append((a, b, e))
        else:
            kept.append((a, b, t))
    write_srt(full_path, sorted(kept + added))
    return len(added)


def full_for(sub):
    """Find the full subtitle that sits beside a forced one (or the reverse), in the same language.

    Returns (full subtitle or None, forced subtitle, language code), or None for a name with no language.
    """
    m = SUB_NAME.search(sub.name)
    if not m:
        return None
    lang = m.group(1).lower()
    stem = sub.name[:m.start()]
    forced = sub.with_name(f"{stem}.{lang}.forced.srt")
    for suffix in ("", ".hi", ".sdh"):
        p = sub.with_name(f"{stem}.{lang}{suffix}.srt")
        if p.exists():
            return p, forced, lang
    return None, forced, lang


def handle_download(args):
    sub = Path(args[0])
    if not sub.exists():
        return
    found = full_for(sub)
    if not found:
        return
    full, forced, lang = found
    if ".forced." in sub.name:
        size = sub.stat().st_size
        if size > MAX_FORCED_BYTES:
            REJECT_DIR.mkdir(exist_ok=True)
            target = REJECT_DIR / f"{datetime.now():%Y%m%d-%H%M%S}_{sub.name}"
            shutil.move(str(sub), target)
            note = ""
            if len(args) >= 5:
                blacklist(lang, *args[1:5])
                note = f", blacklisted {args[1]} {args[2]}"
            print(f"rejected mislabelled forced subtitle ({size} bytes), moved to {target}{note}")
            return
    if full and forced.exists():
        keep = Path("/config/premerge_backup")
        keep.mkdir(exist_ok=True)
        shutil.copy2(full, keep / f"{datetime.now():%Y%m%d-%H%M%S}_{full.name}")
        added = merge(forced, full, lang, max_clash=0.25)
        if added > 0:
            with open("/config/forced_review.log", "a", encoding="utf-8") as log:
                log.write(f"{datetime.now():%Y-%m-%d %H:%M} merged {added} lines, check timing: {full}\n")
        if added < 0:
            with open("/config/forced_review.log", "a", encoding="utf-8") as log:
                log.write(f"{datetime.now():%Y-%m-%d %H:%M} timing doubtful, not merged: {forced}\n")
            print(f"forced timing doubtful, not merged into {full.name}; logged for review")
        else:
            print(f"merged {added} forced lines into {full.name}")


def merge_folders(folders):
    for folder in map(Path, folders):
        for forced in sorted(folder.glob("*.forced.srt")):
            found = full_for(forced)
            if found and found[0]:
                print(f"{forced.name[:40]:40} +{merge(forced, found[0], found[2])}")
            else:
                print(f"{forced.name[:40]:40} no full subtitle in the same language")


if __name__ == "__main__":
    if sys.argv[1:2] == ["--merge"]:
        merge_folders(sys.argv[2:])
    elif len(sys.argv) > 1:
        handle_download(sys.argv[1:])
