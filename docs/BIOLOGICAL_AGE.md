# Biological Age

**Status:** Apple platforms. It replaces Fitness Age and Body Age there. Android still shows those two,
on purpose: this is a fork-only change and the older Swift engines stay byte-identical to their Kotlin twins.

## What the number means

It is an **effective age** (Spiegelhalter 2016): the age at which the average adult carries the all-cause
mortality risk that published cohorts associate with what the strap measures. Adult mortality rises by about
10 % per year of age, so a difference in log-hazard divides by `ln(1.1)` to become years.

It is a population estimate to follow over months. It is not a medical age, not a prediction, and it says
nothing about smoking, blood pressure, blood lipids or body composition, which the strap cannot see.

## How it is calculated

The last **90 days** are averaged, then seven factors are read from a published curve each:

| Factor | Input | Curve | Source |
|---|---|---|---|
| Heart rate asleep | mean of the main night | HR 1.17 per 10 bpm, 45 to 95 bpm | NHANES III (PMC13374445) |
| HRV | RMSSD asleep, geometric mean | HR 1.19 per unit of ln(RMSSD) below the norm | UK Biobank (PMC10558565) |
| Steps | per day | 3 553 → 10 901 steps: HR 1 → 0.47 | Paluch 2022, 15 cohorts (PMC9289978) |
| Exercise | recorded aerobic MET-hours per week | 0 → 31 MET-h: HR 1 → 0.61 | Arem 2015 (PMC4451435) |
| Strength training | recorded minutes per week | 40 min: HR 0.85, flat above | Momma 2022 (PMC9209691) |
| Sleep duration | hours asleep | joint model with regularity; Yin 2017 past 8.5 h | Windred 2024 (PMC10782501), PMC5634263 |
| Sleep regularity | Sleep Regularity Index, noon to noon | 65 → 90: HR 1 → 0.74 | Windred 2024 (PMC10782501) |

Each curve is flat outside the range its study covers, so nothing is extrapolated, then centred on the average
adult. `Tools/bio_age_calibration.py` rebuilds that average from published distributions and prints the
constants the engine hard-codes: heart rate by sex from Quer 2020 (PMC7001906), RMSSD by age and sex from
Lifelines (Tegegne 2020, PMC7734556), steps from All of Us (Master 2022), the others from the studies above.

**Overlap.** A low sleeping heart rate, a high HRV and a lot of exercise travel together, so their effects are
not simply added. Each curve is scaled by the share of its own effect that the other known factors do not
explain: `(R⁻¹s)/s`, kept between 0 and 1, where `R` is the overlap matrix and `s` the spread of each factor.
The overlap is zero where the studies already adjusted for it (strength is pooled independent of aerobic
activity; the two sleep factors come from one joint model).

**Missing factors** are left out and widen the margin. They are never a penalty. Recorded workouts are a floor
on what somebody does, so without step data a short workout list is dropped rather than read as inactivity.

**Margin.** An 80 % interval: the confidence interval of each effect, the uncertainty of the reference and of
the measurement, and the population spread of each missing factor.

**Vitality** is the same gap on another scale, `50 − 2.5 × years`, so the two can never disagree.

Over the reference population the score spreads by 2.6 years (SD), from −4.3 to +5.9 years for 95 % of adults.

## When it is calculated

One point per week, stored on the week's Saturday under `bio_age` and `vitality` (source `<strap>-noop`), with
a 90-day window ending on the week's last day or today. It needs 14 nights with a sleeping heart rate, three
known factors and an age from 18 to 100. The last 13 weeks are recomputed on every pass, since a late sync can
still move them. Every past week is rebuilt when the model version, the date of birth, the sex or the imported
history changes. `fitness_age` and `body_age` points already stored are kept and no longer written.

## What is left out, and why

- **VO₂max** stays a separate reading. The estimate is made from the same heart rate, so it would count twice.
- **SpO₂, skin temperature, breathing rate, sleep stages, strain**: no dose-response curve against mortality
  that fits what a wrist strap measures in healthy adults.

## Assumptions worth knowing

- The overlaps between heart rate and HRV and between steps and exercise (0.5) are judgement, informed by
  published correlations (Altini 2021, PMC8659706). Scaling every overlap by 0.5 or 1.5 moves the age by about
  0.3 year.
- Waking ECG norms of RMSSD are raised by 25 % to compare with a night average. From 0 to 50 % moves it by less
  than 0.1 year.
- 30 % of adults are assumed to do some strength training.
- The studies follow mostly middle-aged and older adults. Below 30, a year of age weighs less on mortality than
  the 10 % used here, so the number is least certain for young adults.
- Association is not causation: lowering a resting heart rate by a beat does not buy the years shown next to it.
- HRV nights kept from before WHOOP 5 intervals were labelled can be off by 2.4 %, which is 0.04 year.

## Code

`BiologicalAgeEngine` (curves, overlap, margin) and `BiologicalAgeHistory` (90-day averages, regularity,
workout energy) in `Packages/StrandAnalytics`; `Strand/Data/BiologicalAge.swift` (reads, weekly points);
`Strand/Screens/BiologicalAgeSection.swift` (Health section, and the breakdown under the trend).
