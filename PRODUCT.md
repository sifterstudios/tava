# Product

<!-- impeccable:product-schema 1 -->

## Platform

ios

The same SwiftUI target also builds a native Mac app with its own window layouts. iPhone,
iPad and Mac carry equal weight: no device is the lead one (owner, 31 December 2026).

## Users

Serious drummers: people who practise several times a week and already know rudiments,
tempo work and playing to a click. They do not need drumming explained. They want to know
where their hours go, whether the work is paying off, and what to play next.

## Product Purpose

Tava is a practice coach for drummers. It times each exercise in a session, logs the tempo
reached, can listen to hits against the click and score how tight they are, and sets all of
it against sleep, mood, time of day and weather. Success is a drummer who practises more
evenly across the skill areas and can see that the practice works.

## Positioning

A drumming tool only, not a general music journal. What matters is the statistics: form
over time, tempo against target, balance across skill areas, and what helps a good day.
Logging exists to feed those, so it must cost almost nothing: one tap for mood, weather
and sleep filled in automatically.

## Operating Context

- At the kit: the device on a stand, sticks in hand, the click in headphones. Glances, not
  reading. Hands are busy, so the next action must be one large target.
- Away from the kit: reviewing the journal, the library and the insights on iPhone, iPad
  or Mac, and logging practice done elsewhere.
- A guided session leads through the day's exercises with click, voice, count-ins and
  notation. Practising freely and planned routines remain.
- Vocabulary is the drummer's: rudiments, sticking, BPM, click, bar, subdivision, fills,
  independence.

## Capabilities and Constraints

- Sections: Today, Journal, Library, Insights. Plus the running session, the metronome,
  Settings and the first-run welcome.
- On device with iCloud sync, no account. Sleep read from Health stays on the device and
  is never synced.
- Listen (timing against the click) is on iPhone and iPad and needs headphones. The Mac
  shows the results.
- Balance is shown as a radar wheel. No letter grades or scores that read like a game
  rank (owner's decision).
- Today's session is planned by rules, each choice with its reason (`docs/coaching.md`). The
  on-device model may pick between plans the rules allow and word the reason. No server and no
  "ask the coach anything" box (owner's decision, December 2026).
- One tap plays the plan as one seamless session. Each exercise is logged on its own.
- Free practice, paid coaching: the journal, the metronome, notation and basic Listen are
  free; Tava Pro is the coach. Prices, the promises on cancelling and what 1.0 holds are in
  `docs/pricing.md` (owner, 2 January 2027). Not built yet.
- Undecided: the App Store page, whether the iCloud production schema is deployed.

## Brand Commitments

- The name Tava.
- Nothing visual is fixed. Colours, shapes, the app icon and the mood faces may all be
  replaced (owner, 31 December 2026).
- The owner rejected the look as of build 196 as "vibecoded" and making little use of its
  own design system. The replacement must be one settled style, applied everywhere, with
  usability and platform best practice first.

## Evidence on Hand

- Demo data: launch argument `-demoData` fills 75 days of sample practice in memory.
- Screenshots of the previous look in `docs/screenshots/`.
- Behaviour stories in `docs/stories.md`.
- No testimonials, user numbers or press. Do not invent any.

## Product Principles

1. The statistics are the product. Logging is the price, so keep it close to free.
2. At the kit, one glance and one large target. Away from it, density is welcome.
3. Speak drummer. Never explain what a paradiddle is.
4. Show, do not grade. A pattern is a hint, not a verdict.
5. Each device gets a layout made for it, in one visual language.

## Accessibility & Inclusion

Dynamic Type, VoiceOver labels, Reduce Motion and both appearances are supported today and
must stay supported. Colour never carries meaning alone: categories also have a symbol.
