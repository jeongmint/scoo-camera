#!/usr/bin/env python3
"""Score the watch's posture rules on labeled recordings, compare a learned baseline, and export a Create ML set.

Recordings come from the watch's 녹화 모드 (SCOOWatch/SensorRecorder.swift), one CSV per take:
    t,label,gravity_x,gravity_y,gravity_z,accel_x,accel_y,accel_z,motion,motion_confidence

    python3 tools/activity/evaluate.py RECORDINGS_DIR [--rate 5] [--report report.md] [--createml OUT_DIR]

- The rules are replayed exactly as the watch runs them: 10-second windows every 2 seconds, the same features
  (`WristFeatures`) and the same thresholds, read from ios/SCOOCommon/FriendActivity.swift so the two never drift.
- The learned baseline is k-nearest neighbours on the window features, tested leave-one-recording-out (a take never
  helps classify itself). It shows how much a trained model can gain before Create ML; it is not shipped.
- --createml writes the takes as replayed at --rate (train/<label>/*.csv and test/<label>/*.csv, about one take in
  five held out per label) with the
  columns a Create ML activity classifier and LearnedPosture.swift read.

Standard library only.
"""
from __future__ import annotations

import argparse
import csv
import math
import random
import re
import sys
from collections import Counter, defaultdict
from dataclasses import dataclass, field
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SWIFT = ROOT / 'ios' / 'SCOOCommon' / 'FriendActivity.swift'
POSTURES = ['lying', 'sitting', 'standing']
LABELS = ['lying', 'sitting', 'standing', 'walking', 'running', 'cycling', 'vehicle', 'unknown']
COLUMNS = ['gravity_x', 'gravity_y', 'gravity_z', 'accel_x', 'accel_y', 'accel_z']


def swift_constants(path: Path = SWIFT) -> dict[str, float]:
    """The rule thresholds and window timing, as written in the Swift source."""
    text = path.read_text()
    wanted = {
        'hangingTilt': r'static let hangingTilt = ([\d.]+)',
        'flatTilt': r'static let flatTilt = ([\d.]+)',
        'stillSway': r'static let stillSway = ([\d.]+)',
        'lyingAfter': r'static let lyingAfter: TimeInterval = ([\d.*\s]+)\n',
        'minimumCount': r'static let minimumCount = (\d+)',
        'hold': r'static let hold: TimeInterval = ([\d.]+)',
    }
    found = {}
    for key, pattern in wanted.items():
        match = re.search(pattern, text)
        if not match:
            raise SystemExit(f'{path.name}: {key} not found; update evaluate.py with the Swift code')
        found[key] = float(eval(match.group(1), {'__builtins__': {}}))  # "5 * 60" → 300
    sensor = (ROOT / 'ios' / 'SCOOWatch' / 'ActivitySensor.swift').read_text()
    found['window'] = float(re.search(r'static let window: TimeInterval = ([\d.]+)', sensor).group(1))
    found['tick'] = float(re.search(r'static let tick: TimeInterval = ([\d.]+)', sensor).group(1))
    return found


@dataclass
class Recording:
    path: Path
    label: str
    t: list[float] = field(default_factory=list)
    rows: list[list[float]] = field(default_factory=list)
    motion: list[tuple[str, int]] = field(default_factory=list)

    @property
    def seconds(self) -> float:
        return self.t[-1] - self.t[0] if len(self.t) > 1 else 0.0


def load(path: Path) -> Recording | None:
    with path.open(newline='') as handle:
        reader = csv.DictReader(handle)
        recording = None
        for row in reader:
            if recording is None:
                recording = Recording(path, row['label'])
            recording.t.append(float(row['t']))
            recording.rows.append([float(row[c]) for c in COLUMNS])
            recording.motion.append((row.get('motion', 'none'), int(row.get('motion_confidence', -1))))
    return recording if recording and recording.rows else None


def resample(recording: Recording, rate: float) -> Recording:
    """Keeps about `rate` readings a second (a 10 Hz take replayed as the 5 Hz watch would see it)."""
    out = Recording(recording.path, recording.label)
    next_time = -math.inf
    for t, row, motion in zip(recording.t, recording.rows, recording.motion):
        if t >= next_time - 1e-6:
            out.t.append(t)
            out.rows.append(row)
            out.motion.append(motion)
            next_time = t + 1 / rate
    return out


def features(rows: list[list[float]]) -> dict[str, float] | None:
    """WristFeatures in FriendActivity.swift, plus a few extra numbers for the learned baseline."""
    if not rows:
        return None
    n = len(rows)
    gx, gy, gz = (sum(r[i] for r in rows) / n for i in range(3))
    length = max(math.sqrt(gx * gx + gy * gy + gz * gz), 1e-6)
    mags = [math.sqrt(r[3] ** 2 + r[4] ** 2 + r[5] ** 2) for r in rows]
    mean = sum(mags) / n
    sway = math.sqrt(sum((m - mean) ** 2 for m in mags) / n)
    spread = [math.sqrt(sum((r[i] - g) ** 2 for r in rows) / n) for i, g in zip(range(3), (gx, gy, gz))]
    return {
        'armTilt': math.degrees(math.asin(min(abs(gx) / length, 1))),
        'handDown': max(-1.0, min(gx / length, 1.0)),
        'sway': sway,
        'sideways': min(abs(gy) / length, 1),
        'count': n,
        'gz': gz / length,
        'gravitySpread': sum(spread),
        'meanMotion': mean,
    }


class Rules:
    """PostureHeuristic in FriendActivity.swift."""

    def __init__(self, c: dict[str, float]):
        self.c = c
        self.still_since: float | None = None

    def classify(self, f: dict[str, float] | None, motion: tuple[str, int] | None, now: float) -> tuple[str, float]:
        c = self.c
        if motion and motion[1] >= 1:
            sure = 0.9 if motion[1] >= 2 else 0.7
            moving = {'walking': 'walking', 'running': 'running', 'cycling': 'cycling', 'automotive': 'vehicle'}
            if motion[0] in moving:
                self.still_since = None
                return moving[motion[0]], sure
        if f is None or f['count'] < c['minimumCount']:
            self.still_since = None
            return 'unknown', 0.2
        if f['armTilt'] >= c['hangingTilt']:
            self.still_since = None
            if f['handDown'] <= 0:
                return 'unknown', 0.3
            return 'standing', min(0.5 + (f['armTilt'] - c['hangingTilt']) / 40 * 0.3, 0.8)
        if f['armTilt'] <= c['flatTilt']:
            if f['sway'] < c['stillSway']:
                since = now if self.still_since is None else self.still_since
                self.still_since = since
                if now - since >= c['lyingAfter']:
                    return 'lying', 0.75 if f['sideways'] > 0.5 else 0.6
            else:
                self.still_since = None
            return 'sitting', 0.6
        self.still_since = None
        return 'unknown', 0.3


@dataclass
class Window:
    recording: str
    label: str
    time: float
    features: dict[str, float]
    rule: str
    motion: tuple[str, int]


def windows(recording: Recording, c: dict[str, float]) -> list[Window]:
    """Every `tick` seconds, the last `window` seconds — as ActivitySensor.decide does."""
    out = []
    rules = Rules(c)
    if not recording.t:
        return out
    start = recording.t[0]
    now = start + c['tick']
    index = 0
    while now <= recording.t[-1] + 1e-9:
        while index < len(recording.t) and recording.t[index] <= now:
            index += 1
        rows = [row for t, row in zip(recording.t[:index], recording.rows[:index]) if now - t <= c['window']]
        motion = recording.motion[index - 1] if index else None
        f = features(rows)
        rule, _ = rules.classify(f, motion, now - start)
        if f:
            out.append(Window(recording.path.name, recording.label, now - start, f, rule, motion or ('none', -1)))
        now += c['tick']
    return out


LEARNED_KEYS = ['armTilt', 'sway', 'sideways', 'gz', 'gravitySpread', 'meanMotion']


def knn_leave_one_recording_out(all_windows: list[Window], k: int = 7) -> list[str]:
    """Learned baseline for postures (moving states stay with the coprocessor, as on the watch)."""
    def vector(w: Window) -> list[float]:
        return [w.features[key] for key in LEARNED_KEYS]

    by_recording = defaultdict(list)
    for i, w in enumerate(all_windows):
        by_recording[w.recording].append(i)
    result = [''] * len(all_windows)
    for name, indexes in by_recording.items():
        train = [w for w in all_windows if w.recording != name and w.label in POSTURES]
        if not train:
            for i in indexes:
                result[i] = all_windows[i].rule
            continue
        vectors = [vector(w) for w in train]
        means = [sum(v[j] for v in vectors) / len(vectors) for j in range(len(LEARNED_KEYS))]
        scales = [max(math.sqrt(sum((v[j] - means[j]) ** 2 for v in vectors) / len(vectors)), 1e-9) for j in range(len(LEARNED_KEYS))]
        scaled = [[(v[j] - means[j]) / scales[j] for j in range(len(LEARNED_KEYS))] for v in vectors]
        for i in indexes:
            w = all_windows[i]
            if w.rule in ('walking', 'running', 'cycling', 'vehicle'):
                result[i] = w.rule
                continue
            q = [(x - means[j]) / scales[j] for j, x in enumerate(vector(w))]
            nearest = sorted(range(len(scaled)), key=lambda n: sum((a - b) ** 2 for a, b in zip(scaled[n], q)))[:k]
            result[i] = Counter(train[n].label for n in nearest).most_common(1)[0][0]
    return result


def table(title: str, truth: list[str], guess: list[str]) -> str:
    labels = [l for l in LABELS if l in truth or l in guess]
    total = len(truth)
    right = sum(t == g for t, g in zip(truth, guess))
    lines = [f'### {title}', '', f'정확도 **{right / total:.1%}** ({right}/{total} 창)', '',
             '| 실제 \\ 판정 | ' + ' | '.join(labels) + ' | 정확도 |', '| --- |' + ' --- |' * (len(labels) + 1)]
    for actual in labels:
        row = [g for t, g in zip(truth, guess) if t == actual]
        if not row:
            continue
        counts = Counter(row)
        lines.append(f'| {actual} | ' + ' | '.join(str(counts.get(l, 0)) for l in labels) + f' | {counts.get(actual, 0) / len(row):.0%} |')
    return '\n'.join(lines) + '\n'


def export_createml(recordings: list[Recording], out: Path, seed: int = 7) -> None:
    random.seed(seed)
    by_label = defaultdict(list)
    for r in recordings:
        by_label[r.label].append(r)
    for label, takes in by_label.items():
        takes = sorted(takes, key=lambda r: r.path.name)
        held = set(random.sample(range(len(takes)), max(1, len(takes) // 5))) if len(takes) >= 2 else set()
        for i, r in enumerate(takes):
            folder = out / ('test' if i in held else 'train') / label
            folder.mkdir(parents=True, exist_ok=True)
            with (folder / r.path.name).open('w', newline='') as handle:
                writer = csv.writer(handle)
                writer.writerow(COLUMNS)
                writer.writerows([[f'{v:.4f}' for v in row] for row in r.rows])


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    parser.add_argument('recordings', type=Path)
    parser.add_argument('--rate', type=float, default=5, help='replay at this many readings a second (watch default 5)')
    parser.add_argument('--report', type=Path, help='write the markdown report here too')
    parser.add_argument('--createml', type=Path, help='write a Create ML activity classifier data set here')
    args = parser.parse_args(argv)

    c = swift_constants()
    recordings = [r for r in (load(p) for p in sorted(args.recordings.glob('*.csv'))) if r]
    if not recordings:
        print(f'{args.recordings}: no recordings (*.csv)', file=sys.stderr)
        return 1
    replayed = [resample(r, args.rate) for r in recordings]
    all_windows = [w for r in replayed for w in windows(r, c)]
    truth = [w.label for w in all_windows]
    rule = [w.rule for w in all_windows]
    learned = knn_leave_one_recording_out(all_windows)

    minutes = Counter()
    for r in recordings:
        minutes[r.label] += r.seconds / 60
    report = ['# 자세 인식 정확도', '',
              f'녹화 {len(recordings)}개 · ' + ' · '.join(f'{l} {m:.0f}분' for l, m in sorted(minutes.items())) +
              f' · {args.rate:g}Hz로 재생 · {c["window"]:g}초 창을 {c["tick"]:g}초마다', '',
              table('v0 규칙 (워치와 같은 규칙)', truth, rule), table('학습 기준선 (k-NN, 녹화 하나씩 빼고 시험)', truth, learned)]
    postures = [i for i, t in enumerate(truth) if t in POSTURES]
    if postures:
        r_ok = sum(rule[i] == truth[i] for i in postures) / len(postures)
        l_ok = sum(learned[i] == truth[i] for i in postures) / len(postures)
        report += ['### 자세만 (누움 · 앉음 · 서 있음)', '', '| 방식 | 정확도 |', '| --- | --- |',
                   f'| v0 규칙 | {r_ok:.1%} |', f'| 학습 기준선 | {l_ok:.1%} |', '']
    text = '\n'.join(report)
    print(text)
    if args.report:
        args.report.write_text(text)
    if args.createml:
        # The replayed takes, so a 10 Hz recording trains a model at the rate the watch will feed it.
        export_createml(replayed, args.createml)
        window = round(args.rate * 10)
        print(f'Create ML 데이터: {args.createml}/train, {args.createml}/test '
              f'({args.rate:g}Hz, Prediction Window Size {window} = 10초)')
    return 0


if __name__ == '__main__':
    sys.exit(main())
