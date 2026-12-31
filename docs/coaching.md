# How Tava coaches

The rules are in `Tava/Logic/SessionPlan.swift` (the plan), `Coach.swift` (tempo advice) and
`CoachMemory.swift` (questions). This page says what they are and what they rest on. Where a
number is our own judgement, it says so.

## The rules

**Shape.** A warm-up of about a fifth of the time, at most eight minutes and all at one tempo.
Then one to six exercises. From 20 minutes, something to end on.

**What gets in.** Each exercise collects points and the strongest reason is the one shown:
- its skill area had none, or under a twentieth, of the last four weeks;
- it is ready to go up, or needs to come down;
- it is within 8% of its target;
- it has not been played for a while. Shaky things are due after a day, settled ones after a week.

A second exercise from the same area counts for less. What was already played today counts
for much less.

**Tempo.** Up 4 BPM after three tight takes or two solid ratings in a row. Down 8 after two
loose takes, one shaky rating or "too fast". Four judged sessions at one tempo
without going up: down 8, to come at it from below. Otherwise it stays. At most two go up in
a session, rounds included and the warm-up aside. The rounds of one session count as one.

**Rounds.** Work that would run past three and a half minutes comes back for another round.

**Easy days.** Under six hours' sleep, the lowest mood, tired hands, or twice the usual playing
over three days (and at least two hours): nothing goes up and nothing new comes in.

**Questions.** See S29 in `stories.md`.

## What they rest on

| Rule | Evidence | How strong |
| --- | --- | --- |
| Come back to an exercise instead of staying on it | [Carter and Grahn 2016](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC4989027/): clarinettists who switched between pieces were rated somewhat better later than after blocked practice | One small study in music. Modest effect |
| Slow down when it falls apart, instead of repeating it | Duke, Simmons and Cash 2009 ([overview](https://cml.music.utexas.edu/research/skill-learning-and-procedural-memory)): among 17 pianists, how errors were handled went with retention, and the amount of practice did not | Correlation. We read summaries, not the paper |
| Keep the tempo where it is demanding but possible | [Guadagnoli and Lee 2004](https://experts.mcmaster.ca/scholarly-works/1313883), the challenge point | A framework, not a dose |
| Spread an exercise over days | Simmons 2012 on distributed music practice; [a review of sleep and motor learning](https://pmc.ncbi.nlm.nih.gov/articles/PMC5553926) | Fair for accuracy after sleep |
| Ease off after unusual amounts of playing | [Drummers' playing-related disorders](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC9128529/): about three in four report one in their lifetime | How common it is, not that easing off prevents it |

Not shown by anything we found, so Tava does not claim it: that a warm-up prevents injury, or what
the right gap in a flam is in milliseconds. The step sizes (4 up, 8 down), scores (80 and 55),
sleep and load limits and flam widths are our judgement and should be tuned against
real practice.

## The model on the device

Where Apple Intelligence is on, the rules make up to three complete plans. The on-device model
picks one and writes one sentence. `CoachWriter.checked` drops the sentence unless it is about
an exercise in the plan, links what happened to what to do, names no other exercise, ends on that
exercise's own tempo and uses no other numbers than its facts. The model never sets a tempo, chooses an exercise
or asks a question.
