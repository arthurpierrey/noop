#!/usr/bin/env python3
"""Reference distribution behind BiologicalAgeEngine's centring constants.

An effective age is always relative to somebody: zero years means "the same log-hazard as the average
adult". This script rebuilds that average from published population distributions, evaluates every
factor curve over it, and prints the mean and standard deviation the Swift engine hard-codes, plus the
spread and the uncertainty check quoted in docs/BIOLOGICAL_AGE.md. Standard library only, no user data.

    python3 Tools/bio_age_calibration.py
"""

import math
import random
from statistics import NormalDist, fmean, pstdev

YEAR = math.log(1.1)  # log-hazard per year of adult ageing (mortality doubles about every 7 years)
ln = math.log

# (x, log hazard) anchors, transcribed from the source tables listed in docs/BIOLOGICAL_AGE.md.
CURVES = {
    "steps": [(3553, 0.0), (5801, ln(0.60)), (7842, ln(0.55)), (10901, ln(0.47))],
    "exercise": [(0, 0.0), (3.75, ln(0.80)), (11.25, ln(0.69)), (18.75, ln(0.63)), (31.25, ln(0.61))],
    "strength": [(0, 0.0), (40, ln(0.85))],
    "sleepDuration": [(5.54, 0.0), (6.34, ln(0.89)), (6.82, ln(0.89)), (7.28, ln(0.84)), (8.5, ln(0.84)),
                      (10.0, ln(0.84) + 1.5 * ln(1.13))],
    "sleepRegularity": [(65.1, 0.0), (75.6, ln(0.83)), (81.0, ln(0.78)), (85.2, ln(0.75)), (89.8, ln(0.74))],
}
HR_SLOPE = ln(1.17) / 10  # per bpm
HRV_SLOPE = ln(1.19)      # per unit of ln(RMSSD) below the norm

FACTORS = ["sleepingHeartRate", "hrv", "steps", "exercise", "strength", "sleepDuration", "sleepRegularity"]
OVERLAP = {
    ("sleepingHeartRate", "hrv"): 0.50, ("sleepingHeartRate", "steps"): 0.25,
    ("sleepingHeartRate", "exercise"): 0.30, ("sleepingHeartRate", "sleepRegularity"): 0.10,
    ("hrv", "steps"): 0.15, ("hrv", "exercise"): 0.20, ("hrv", "sleepRegularity"): 0.10,
    ("steps", "exercise"): 0.50,
}


def interp(x, points):
    if x <= points[0][0]:
        return points[0][1]
    for (x0, y0), (x1, y1) in zip(points, points[1:]):
        if x <= x1:
            return y0 + (y1 - y0) * (x - x0) / (x1 - x0)
    return points[-1][1]


NORMAL = NormalDist()


def quantile(factor, p):
    """Value of `factor` at population quantile `p`. Heart rate and HRV are expressed relative to the
    sex and age reference, so their centre is zero by construction."""
    z = NORMAL.inv_cdf(p)
    if factor == "sleepingHeartRate":
        return 7.7 * z                                    # Quer 2020: 65.5 +/- 7.7 bpm
    if factor == "hrv":
        return 0.48 * z                                   # ln-scale spread of RMSSD, Altini 2021
    if factor == "steps":
        return 7731 * math.exp(0.3824 * z)                # All of Us: median 7731, IQR 5867-9827
    if factor == "exercise":                              # Arem 2015: share of adults per category
        return interp(p, [(0.0799, 0.0), (0.08, 0.1), (0.34, 7.5), (0.598, 15), (0.777, 22.5),
                          (0.965, 40), (0.994, 75), (1, 100)])
    if factor == "strength":                              # assumption: 30 % do any, spread over 10-150 min
        return 0.0 if p < 0.70 else interp(p, [(0.70, 10), (1.0, 150)])
    if factor == "sleepDuration":
        return 6.77 + 1.0 * z                             # Windred 2024
    return interp(p, [(0.0, 40), (0.1, 65.1), (0.25, 73.8), (0.3, 75.6), (0.5, 81.0), (0.7, 85.2),
                      (0.75, 86.3), (0.9, 89.8), (1.0, 98)])  # Windred 2024


def log_hazard(factor, x):
    if factor == "sleepingHeartRate":
        return HR_SLOPE * x
    if factor == "hrv":
        return -HRV_SLOPE * max(-1.2, min(1.2, x))
    return interp(x, CURVES[factor])


def reference(n=20000):
    out = {}
    for factor in FACTORS:
        values = [log_hazard(factor, quantile(factor, (i + 0.5) / n)) for i in range(n)]
        out[factor] = (fmean(values), pstdev(values))
    return out


def solve(matrix, rhs):
    a = [row[:] + [b] for row, b in zip(matrix, rhs)]
    n = len(a)
    for c in range(n):
        pivot = max(range(c, n), key=lambda r: abs(a[r][c]))
        a[c], a[pivot] = a[pivot], a[c]
        for r in range(n):
            if r != c:
                k = a[r][c] / a[c][c]
                a[r] = [x - k * y for x, y in zip(a[r], a[c])]
    return [a[i][n] / a[i][i] for i in range(n)]


def weights(sd, scale=1.0, factors=FACTORS):
    def r(a, b):
        return 1.0 if a == b else scale * OVERLAP.get((a, b), OVERLAP.get((b, a), 0.0))
    matrix = [[r(a, b) for b in factors] for a in factors]
    return {f: max(0.0, min(1.0, x / sd[f])) for f, x in zip(factors, solve(matrix, [sd[f] for f in factors]))}


def main():
    ref = reference()
    sd = {f: s for f, (_, s) in ref.items()}
    print("factor              mean      sd        weight (all seven known)")
    w = weights(sd)
    for f in FACTORS:
        print(f"{f:<18} {ref[f][0]:+.4f}   {sd[f]:.4f}    {w[f]:.3f}")
    for scale in (0.0, 0.5, 1.5):
        print(f"weights, overlap x{scale}:", {f: round(v, 2) for f, v in weights(sd, scale).items()})

    # Spread of the score across a population whose factors overlap as assumed.
    rng = random.Random(7)
    n = 40000
    size = len(FACTORS)
    matrix = [[1.0 if i == j else OVERLAP.get((FACTORS[i], FACTORS[j]), OVERLAP.get((FACTORS[j], FACTORS[i]), 0.0))
               for j in range(size)] for i in range(size)]
    low = [[0.0] * size for _ in range(size)]
    for i in range(size):
        for j in range(i + 1):
            s = matrix[i][j] - sum(low[i][k] * low[j][k] for k in range(j))
            low[i][j] = math.sqrt(s) if i == j else s / low[j][j]
    totals = []
    for _ in range(n):
        e = [rng.gauss(0, 1) for _ in range(size)]
        total = 0.0
        for i, f in enumerate(FACTORS):
            # Latent normals point towards risk; every factor but heart rate lowers risk as it rises.
            z = sum(low[i][k] * e[k] for k in range(i + 1))
            p = NORMAL.cdf(z if f == "sleepingHeartRate" else -z)
            p = min(max(p, 1e-6), 1 - 1e-6)
            total += w[f] * (log_hazard(f, quantile(f, p)) - ref[f][0]) / YEAR
        totals.append(total)
    totals.sort()
    print(f"population spread: sd {pstdev(totals):.2f} y, 2.5-97.5 % "
          f"{totals[int(n * .025)]:+.1f} to {totals[int(n * .975)]:+.1f} y")


if __name__ == "__main__":
    main()
