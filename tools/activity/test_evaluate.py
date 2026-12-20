"""Checks evaluate.py on made-up recordings (not real data): python3 -m unittest tools/activity/test_evaluate.py"""
import csv
import math
import random
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import evaluate  # noqa: E402


def fake(folder: Path, name: str, label: str, seconds: float, gravity, wobble: float, motion=('stationary', 2), rate=10):
    rng = random.Random(name)
    with (folder / name).open('w', newline='') as handle:
        writer = csv.writer(handle)
        writer.writerow(['t', 'label', *evaluate.COLUMNS, 'motion', 'motion_confidence'])
        for i in range(int(seconds * rate)):
            g = [x + rng.gauss(0, 0.01) for x in gravity]
            a = [rng.gauss(0, wobble) for _ in range(3)]
            writer.writerow([f'{i / rate:.3f}', label, *[f'{v:.4f}' for v in g + a], motion[0], motion[1]])


class EvaluateTests(unittest.TestCase):
    def test_constants_come_from_swift(self):
        c = evaluate.swift_constants()
        self.assertEqual(c['lyingAfter'], 300)
        self.assertEqual(c['hold'], 8)
        self.assertEqual(c['window'], 10)
        self.assertEqual(c['tick'], 2)
        self.assertLess(c['flatTilt'], c['hangingTilt'])

    def test_features_match_the_swift_test(self):
        rows = [[0.98, 0.1, 0.1, 0.02 + (0.01 if i % 2 == 0 else -0.01), 0, 0] for i in range(50)]
        f = evaluate.features(rows)
        self.assertGreater(f['armTilt'], 75)
        self.assertAlmostEqual(f['sway'], 0.01, places=4)

    def test_end_to_end(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            for take in range(3):
                fake(folder, f'standing_{take}.csv', 'standing', 120, [0.95, 0.2, -0.1], 0.02)
                fake(folder, f'sitting_{take}.csv', 'sitting', 120, [0.1, 0.05, -0.99], 0.02)
                fake(folder, f'lying_{take}.csv', 'lying', 420, [0.05, 0.9, -0.3], 0.002)
                fake(folder, f'walking_{take}.csv', 'walking', 60, [0.7, 0.1, -0.7], 0.2, motion=('walking', 2))
            report = folder / 'report.md'
            out = folder / 'createml'
            self.assertEqual(evaluate.main([str(folder), '--report', str(report), '--createml', str(out)]), 0)
            text = report.read_text()
            self.assertIn('v0 규칙', text)
            self.assertIn('학습 기준선', text)
            # Rules: lying only after 5 still minutes, so the learned baseline should beat them on postures here.
            self.assertTrue((out / 'train' / 'sitting').is_dir())
            self.assertEqual(sum(1 for _ in (out / 'test').rglob('*.csv')), 4, 'one take in five (at least one) per label')
            with next((out / 'train').rglob('*.csv')).open() as handle:
                self.assertEqual(next(csv.reader(handle)), evaluate.COLUMNS)
            # The 10 Hz takes are exported as the 5 Hz watch sees them (120 s → about 600 rows, not 1200).
            with (out / 'train' / 'standing').glob('*.csv').__next__().open() as handle:
                rows = sum(1 for _ in handle) - 1
            self.assertLess(abs(rows - 600), 10)

    def test_resample_keeps_the_rate(self):
        r = evaluate.Recording(Path('x.csv'), 'sitting', [i / 10 for i in range(100)], [[0] * 6] * 100, [('none', -1)] * 100)
        self.assertEqual(len(evaluate.resample(r, 5).t), 50)


if __name__ == '__main__':
    unittest.main()
