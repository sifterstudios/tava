# Experience stories

Tava is a practice journal for a drummer who practises several hours most days and wants to
see that the hours lead somewhere. Each story has an ID used in tests and pull requests.

Assumptions are marked (assumption). They come from the first brief, not from watching anyone
use the app.

## S1. Log a practice session while playing

I sit down at the kit with the phone on a stand. I want to start in one tap, say what I'm
working on, and not touch the phone again until I change exercise.

- From Today, "Start practice" opens the session and asks what I'm practising.
- Picking an exercise starts its clock. The tempo starts from the last one I used for that
  exercise. If I have never logged one, I can add a tempo when I am ready (S12).
- I can change the tempo with plus and minus, by holding either, or by tapping the beat.
- "Start click" plays a metronome at that tempo. It keeps playing with the screen locked and
  mixes with music from another app.
- "Next" lets me pick the next exercise. The one I was on is saved with its time and tempo.
- The screen stays on during a session.
- If I leave the session screen, or the app is closed, the clock keeps counting. A bar above
  the tab bar shows what is running and takes me back.
- "Finish" ends the session. Anything under five seconds is dropped as a mistake.

## S2. Check in on the day in a few seconds

I don't want to write a diary. I want one tap for how I felt and to have the weather filled
in for me, so I can later see whether either makes a difference.

- Today shows five faces, from Rough to Great. One tap saves it; tapping the same face again
  clears it.
- The weather is one tap from a menu. "Use current weather" asks for my location once and,
  from then on, fills in the weather by itself when I open the app.
- If location is off or the weather can't be fetched, the card says so and I can still pick
  it by hand.
- A line of text is optional.
- I can fill in or change the check-in for an earlier day from the Journal.

## S3. See whether I'm improving

After a few weeks I want to see where my time went and whether my tempos are going up.

- Insights shows total time, time per day, days practised and my streak for the last week,
  month, three months or year.
- "Where the time went" splits the time by category, largest first.
- "Tempo" shows the best tempo per day for one exercise, with its target as a dashed line.
- "How you felt" and "Weather" show the average practice time and average rating for days
  with each mood and each kind of weather. With under 14 days of check-ins the card says the
  numbers are still thin.
- Each exercise in the Library has its own tempo chart and history.

## S4. Keep a library of what I practise

- The Library lists exercises by category. A new one needs only a name and a category; a
  target tempo and notes are optional.
- With an empty library I can add a starter set of common drum exercises in one tap.
- I can favourite an exercise so it comes first when I pick what to practise, and archive one
  I no longer use without losing its history.
- Deleting an exercise keeps the practice already logged.

## S5. Fix the record afterwards

- The Journal lists every day with practice or a check-in, newest first, with the month's
  total.
- I can add practice I did away from the phone, and change the time, tempo, rating and note
  of any entry, or delete it.

## S6. My data is mine

- The journal is stored on the phone and syncs through my own iCloud account. There is no
  Tava account and no Tava server.
- Settings can export everything as one JSON file.

## Open questions that need watching someone use it

- Is one tap for "Next" enough at the kit, or does it need larger targets or a foot pedal or
  headphone-button shortcut? (assumption: on-screen buttons are enough)
- Are five moods the right grain, or would three be quicker? (assumption: five)
- Do sleep and energy belong in the check-in? The first brief asked only for how the day felt
  and the weather, so they are left out.

## S7. Practise a planned routine

Most days I work through the same blocks. I want to set them up once and then not think
about the clock.

- In the Library I can make a routine: a name and a list of exercises, each with planned
  minutes. I can reorder and remove steps.
- Routines with at least one exercise show on Today. One tap starts the first step.
- The session shows which step I'm on and how much of its time is left.
- When a step's time is up, a short signal plays and the next step starts, with its own
  tempo. Each step is logged with exactly its planned time, also if the phone was asleep
  when the change was due.
- With "Move on automatically" off, nothing changes until I press Next, which goes straight
  to the next step.
- I can leave the plan at any point with "Choose another". That exercise is timed freely.
- After the last step the clock stops and the session says the routine is complete.
- Deleting a routine keeps the practice already logged. Deleting an exercise removes it from
  routines.
## S8. Shape the click to what I'm practising

- Each beat of the bar is a dot. Tapping a dot steps that beat through normal, accented and
  silent, so I can accent 2 and 4 or drop a beat to test my time.
- I can have the click play eighths, triplets or sixteenths inside each beat. Those clicks
  are quieter than the beat.
- "Speed up gradually" raises the tempo by a step I choose every few bars until it reaches
  a target. In a session the target is the exercise's target tempo. Every change lands on a
  bar line.
- While it speeds up I can stay at the tempo reached, and changing the tempo by hand also
  ends it. The tempo logged for the exercise is the one reached.
## S9. See the session without opening the app

- While a session runs, the Lock Screen and the Dynamic Island show the exercise, its clock
  counting up, and the tempo. A paused exercise shows "Paused" and the time it stopped at.
- Tapping it opens the session.
- When the session is finished the Lock Screen entry goes away.
- A Home Screen widget shows today's practice time against my goal and my streak. The same
  is available as a small Lock Screen widget. After midnight it starts the day at zero.

## S11. See what the session came to

- When I finish a session, a summary shows the total time and each exercise with its time
  and tempo.
- A tempo above my previous best for that exercise is marked with how much it went up, and
  the summary says how many new bests there were.
- A session with nothing worth keeping shows no summary.

## S12. Open Tava for the first time

- The first time I open Tava with an empty journal, one screen says what it is for and lets
  me start with a set of drum exercises or an empty library. It does not come back.
- If I already have a journal, from an earlier version or from iCloud, I do not see it.
- The first time I play an exercise no tempo is logged until I add one. It then starts a
  fifth under the target, so the target stays a goal and the chart only shows tempos I chose.
- After typing a note about the day I can close the keyboard with Done or by scrolling.

## S13. Come back tomorrow

- Today opens on my streak: the number of days in a row, and my best if this is not it.
- Under it is this week, one square per day. A square fills with the share of my daily goal
  I reached and shows a check when I reached it. Today is outlined. Days to come are dimmed.
- If I have not practised today the streak still stands and the screen says to practise
  today to keep it going.
- Tapping a day opens that day in the journal.
- The look: corners are almost square, buttons sit on a shadow and sink when pressed, lists
  are flat sheets. System bars and system controls keep their own shape.

## S14. Use Tava on an iPad

- On an iPad the four sections are in a sidebar I can hide. In a narrow split view the app
  falls back to the iPhone layout.
- Today puts the streak, the goal and the start button on the left and the day's check-in
  and what I practised on the right.
- Insights shows its four numbers in one row and its cards in two columns.
- Lists, the session and the metronome keep a readable width instead of stretching.
- The iPad works in any orientation.

## S15. Use Tava on a Mac

- Tava is a Mac app laid out for a window, not a phone screen in one. A sidebar holds the
  four sections and the journal is the same one through iCloud.
- Today is a desk in three columns: my streak, week and goal on the left; the session in
  the middle; the day's check-in and what I practised on the right.
- With no session running the middle is my exercise list with search. Clicking an exercise
  starts timing it right there. No sheet opens and the window never closes.
- While a session runs its clock and Finish stay at the top of the middle column, also while
  I choose what is next.
- In Library and Journal the list is on the left and what I select opens beside it.
- The metronome opens in a small window of its own (Shift-Command-M).
- The Practice menu starts or shows a session (Shift-Command-P) and starts or stops the
  click (Shift-Command-K). Command-1 to Command-4 switch sections. Settings open with
  Command-comma.
- In another section a bar along the bottom shows the running session and leads back to it.
- There is no Lock Screen timer, widget or haptics on the Mac.
