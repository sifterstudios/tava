# Experience stories

Tava is a practice coach for drummers, and only for drummers. It is for someone who practises
several hours most days and wants to see that the hours lead somewhere, what helps, and what to
play next. Each story has an ID used in tests and pull requests.

Assumptions are marked (assumption). They come from the first brief, not from watching anyone
use the app.

## S1. Log a practice session while playing

I sit down at the kit with the phone on a stand. I want to start in one tap, say what I'm
working on, and not touch the phone again until I change exercise.

- From Today, "Practise freely" opens the session and asks what I'm practising.
  On iPhone and iPad I can cancel before picking anything without leaving an empty session.
- Picking an exercise starts its clock. The tempo starts from the last one I used for that
  exercise. If I have never logged one, I can add a tempo when I am ready (S12).
- I can change the tempo by turning the dial, with plus and minus, by typing the number, or
  by tapping the beat (S30).
- "Start click" plays a metronome at that tempo. It keeps playing with the screen locked and
  mixes with music from another app.
- In free practice, "Next" pauses the exercise while I choose. The click can keep playing,
  but the trainer holds the tempo I reached. "Cancel" resumes only a clock that was running.
  Choosing another exercise or finishing saves the time I played, excluding the gap.
- The screen stays on during a session.
- If I leave the session screen or close the app, a running clock keeps counting and a
  paused one stays paused. The session bar shows the state and takes me back.
- "Finish" ends the session. Anything under five seconds is dropped as a mistake.

## S2. Check in on the day in a few seconds

I don't want to write a diary. I want one tap for how I felt and to have the weather and my
sleep filled in for me, so I can later see whether any of it makes a difference (S17).

- Today shows five steps from Rough to Great on one bar. One tap saves my mood. Tapping
  the same step again clears it.
- The weather is one tap from a menu. "Use current weather" asks for my location once and,
  from then on, fills in the weather by itself when I open the app.
- If location is off or the weather can't be fetched, the check-in says so and I can still pick
  it by hand.
- A line of text is optional.
- I can fill in or change the check-in for an earlier day from the Journal.

## S3. See whether I'm improving

After a few weeks I want to see where my time went and whether my tempos are going up.

- Insights shows total time, time per day, days practised and my streak for the last week,
  month, three months or year.
- "Where the time went" splits the time by category, largest first.
- "Tempo" shows the best tempo per day for one exercise, with its target as a dashed line.
- What helps and what is neglected are in S16 and S17.
- Each exercise in the Library has its own tempo chart and history.

## S4. Keep a library of what I practise

- The Library lists exercises by category. A new one needs only a name and a category; a
  target tempo and notes are optional.
- With an empty library I can add warm-ups, grooves, fills, independence, reading and the
  common rudiments in one tap, all written out in notation with a starting tempo and a
  target. Later, the Add menu brings in the ones I lack.
- I can favourite an exercise so it comes first when I pick what to practise, and archive one
  I no longer use without losing its history.
- Deleting an exercise keeps the practice already logged.

## S5. Fix the record afterwards

- The Journal lists every day with practice or a check-in, newest first, with the month's
  total.
- I can add practice I did away from the phone on the day it happened.
- A finished entry opens under its own row. Changes to the time, tempo, rating and note
  save immediately. I can also delete the entry there.

## S6. My data is mine

- The journal is stored on the phone and syncs through my own iCloud account. There is no
  Tava account and no Tava server.
- Settings can export everything as one JSON file.

## Open questions that need watching someone use it

- Is one tap for "Next" enough at the kit, or does it need larger targets or a foot pedal or
  headphone-button shortcut? (assumption: on-screen buttons are enough)
- Is the tempo dial's gearing right with sticks in hand: a quarter turn is about 22 BPM?
  Does a drummer reach for the dial, the buttons or the number first? (assumption: the dial;
  nobody has turned it at a kit yet)
- Are five moods the right grain, or would three be quicker? (assumption: five)
- Is "form" a number a drummer trusts? It mixes ratings, tempo and timing. (assumption: yes,
  as long as Insights says what it is made of)
- Is an even spread over the eight areas what a drummer means by all-round? A jazz player and
  a metal player would weigh them differently. (assumption: even, for now)

## S7. Practise a planned routine

Most days I work through the same blocks. I want to set them up once and then not think
about the clock.

- In the Library I can make a routine: a name and a list of exercises, each with planned
  minutes. I can reorder and remove steps.
- Routines with at least one exercise show on Today. One tap starts the first step.
- The session shows which step I'm on and how much of its time is left.
- When a step's time is up, a short signal plays and the next step starts, with its own
  tempo. Each step is logged with its planned time.
- A routine that moves on by itself plays like a guided session (S26): counted in, with a
  voice, and without the click stopping. Each step lasts its minutes to the nearest bar, and
  the count-in is not part of them. If the app is closed, the step ends when it would have,
  and steps nobody played are not logged.
- With "Move on automatically" off, nothing changes until I press Next, which goes straight
  to the next step.
- I can leave the plan at any point with "Choose another exercise". That exercise is timed freely.
- After the last step the clock stops and the session says the routine is complete.
- Deleting a routine keeps the practice already logged. Deleting an exercise removes it from
  routines.
## S8. Shape the click to what I'm practising

- Each beat of the bar is a dot. Tapping a dot steps that beat through normal, accented and
  silent, so I can accent 2 and 4 or drop a beat to test my time.
- I can have the click play eighths, triplets or sixteenths inside each beat, with one tap
  (S30). Those clicks are quieter than the beat.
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
- I can rate each exercise on a five-step bar. "Done" closes the summary.
- A session with nothing worth keeping shows no summary.

## S12. Open Tava for the first time

- The first time I open Tava with an empty journal, one screen says what it is for and lets
  me start with a set of drum exercises or an empty library. It does not come back.
- If I already have a journal, from an earlier version or from iCloud, I do not see it.
- The first time I play an exercise no tempo is logged until I add one. It then starts a
  fifth under the target, so the target stays a goal and the chart only shows tempos I chose.
- After typing a note about the day I can close the keyboard with Done or by scrolling.

## S13. Come back tomorrow

- The week on Today shows my streak in days and my best if this is not it. It follows
  the plan and routines on iPhone and iPad and leads the left column on the Mac.
- The plot below the streak has one line per day. Peaks show when I practised. The duration sits
  beside the line with a check when I reached my goal. Today's line is heavier and days
  to come are dimmed.
- If I have not practised today the streak still stands and the screen says to practise
  today to keep it going.
- I can open today or a past day from its line. Future days cannot be opened.
- The main action is solid ink. Hairlines separate groups, and system bars and controls
  keep their own shape.

## S14. Use Tava on an iPad

- On an iPad the four sections are in a sidebar I can hide. In a narrow split view the app
  falls back to the iPhone layout.
- In wide Today the planned session, routines and week are on the left.
  The day's check-in and what I practised are on the right.
- In wide Insights the four numbers sit in one row. The wheel and tempo are on the left,
  factors on the right, and "Where the time went" spans both columns below them.
- Lists, the session and the metronome keep a readable width instead of stretching.
- The iPad works in any orientation.

## S15. Use Tava on a Mac

- Tava is a Mac app laid out for a window, not a phone screen in one. A sidebar holds the
  four sections and the journal is the same one through iCloud.
- Today is a desk in three columns: my streak, week and goal on the left; the session in
  the middle; the day's check-in and what I practised on the right.
- With no session running the middle is today's session. "Practise freely" shows my exercise
  list with search, and clicking an exercise starts timing it right there. No sheet opens and the window never closes.
- While a session runs its clock and Finish stay at the top of the middle column, also while
  I choose what is next.
- In Library and Journal the list is on the left and what I select opens beside it.
- The metronome opens in a small window of its own (Shift-Command-M).
- The Practice menu starts or shows a session (Shift-Command-P) and starts or stops the
  click (Shift-Command-K). Command-1 to Command-4 switch sections. Settings open with
  Command-comma.
- In another section a bar along the bottom shows the running session and leads back to it.
- A past day clicked in Today's pulse plot covers the desk, with a button back to Today.
  A running session keeps going underneath and shows in the bar along the bottom.
- The sidebar is the Mac's own, and Settings is a window with its fields in two columns.
  Nothing is edited in a sheet. Rows and buttons answer the pointer.
- The welcome screen is one column in the middle of the window.
- There is no Lock Screen timer, widget or haptics on the Mac.

## S16. See my drumming all round

I want to know what I am strong at and what I keep avoiding, without doing the sums myself.

- Insights shows a wheel with eight spokes: rudiments, technique, grooves, fills,
  independence, reading, songs and improvisation. A spoke reaches further out the more time
  the area got in the period and the better it went. There are no grades.
- "Better" comes from my ratings, my timing where Tava has listened, and how close my tempo
  is to the targets I set. An area I practise but never rate sits in the middle.
- Under the wheel it names my strongest area and up to three thin ones.
- With under an hour of practice in the period Insights says so instead of drawing a wheel.
- VoiceOver reads each area with its level out of 100.

## S17. Know what helps

- The check-in holds last night's sleep next to mood and weather. On iPhone and iPad I can
  let Tava read sleep from Health; it then fills in every night by itself, also for the last
  three months. Without Health data I can pick the hours by hand, on any device.
- Tava asks for nothing in Health but sleep, and only when I choose "Read from Health". If
  Health cannot be read the check-in says so, which is not the same as Health holding no sleep.
- Sleep stays on the device it was read or entered on. It is not part of the journal that
  syncs through iCloud and is left out of device backups, because health data may not be
  stored in iCloud. So the Mac only knows the nights I enter there. The export includes it.
- Insights has one list, "What affects your playing": sleep, mood, time of day, days off and
  weather. Each compares my form on the days of one kind with the others.
- Form is 0 to 100 for a day: my ratings, my timing, and my tempo against my own earlier
  best. Insights explains how it is calculated.
- A line says "You play best …" only when both sides have at least four days and differ by
  six points or more. Otherwise it says there is no clear difference, or that it needs more
  days, or what to turn on.
- The clearest differences come first.

## S18. Find today's session already planned

I open Tava and want to play, not to decide.

- Today opens with a whole session: a warm-up, the exercises worth working on, each with its
  tempo and the reason it is there, and something to end on. One tap plays it.
- Minus and plus make it shorter or longer, from 5 to 90 minutes. The plan reshapes at once
  and remembers the length I chose.
- I can swap an exercise for another, leave one out, add one, change what I end on, skip the
  warm-up, or choose the kind of session: balanced, pushing on, tidying up or easy. What I put
  in stays when I change the length. "Save as routine" keeps the session.
- What I play shapes the next plan: tempo goes up only on evidence and comes down when it was
  loose. At most two exercises go up in one session, besides the
  warm-up, and at most one is new.
- After a short night, a rough day, tired hands or twice my usual playing, nothing goes up and
  Today says why.
- The rules in `docs/coaching.md` decide. On devices with Apple Intelligence its on-device
  model picks between the kinds of session the rules allow and words the reason. Its sentence is shown only if it is
  about an exercise in the plan and every number in it is right. Elsewhere the rules' own
  sentence stands. Nothing leaves the device, and there is nowhere to type a question.

## S19. A library for drummers

- The Library can add the 40 standard rudiments in one tap, each with its sticking. Ones I
  already have, by name, are skipped.
- An exercise's notes, such as the sticking, show under its name while I play it.

## S20. Let Tava hear how tight I am

I play along with the click and want to know, without recording and replaying myself, whether
I sit on it or scatter around it.

- In a session with a tempo, "Listen to my timing" starts a take. The click starts if it was
  off. The first time, iOS asks for the microphone.
- Each hit shows as a mark left (ahead) or right (behind) of the click, the newest strongest.
- After 16 hits the take has numbers: tightness from 0 to 100, the scatter in milliseconds,
  and whether I am ahead of, behind or on the click. They update as I play.
- Tightness comes from the scatter alone: 100 is no scatter, 0 is 40 ms or more. Playing
  steadily ahead of the click is still tight.
- For a written rudiment each hit is measured against a written stroke, including
  thirty-seconds and sixteenth-note triplets. A rest has no strokes to land on.
- For other exercises the grid comes from what the click counts. With the click on beats,
  eighths or sixteenths, hits are judged on a sixteenth grid. With the click on triplets
  they are judged as triplets, or as sextuplets when I play more than four and a half notes
  to the beat. The grid is never picked by which one my hits happen to fit.
- If I sit steadily ahead or behind, even half-way between two notes, I am still tight.
  The same holds while the tempo speeds up: the same lateness at every tempo is one offset.
- Switching the click between triplets and straight notes ends the take as it stood.
- The take ends when I stop it, stop the click, move to the next exercise, finish, leave
  the app or lose the headphones. The click then goes back to a session that cannot record,
  with a short gap if it is still playing. It is saved to the exercise being played, and a new take replaces it.
- The click must be in headphones. On the speaker the button explains why instead of
  listening. With uncalibrated wireless headphones ahead and behind are left out, since their delay is
  only estimated; tightness is still shown.
- No sound is stored or sent anywhere. Only the time of each hit is used, and only during
  the take.
- Tightness shows on the entry in Today, the Journal and the session summary, and each
  exercise gets a chart of it over time. It counts towards form (S17), the wheel (S16) and
  tomorrow's plan (S18).
- Listen is on iPhone and iPad. The Mac shows the results.

Not yet known, and only a drummer at a kit can tell:
- whether hits are picked out reliably on a real kit, with cymbals, ghost notes and a loud room.
  On six snare recordings at 48 kHz, an independent detector marked 264 strokes after
  excluding a common transient 29 ms into each recording. Tava matched 263 within 15 ms
  and reported one hit with no match. Tava marked the matched hits
  5.8 ms later on average, with a standard deviation of 1.7 ms. This comparison cannot
  establish the timing accuracy of a phone microphone. In synthetic cymbal tests Tava
  often missed strokes on a ringing cymbal. Real cymbals remain untested;
- whether a click leaking from the headphones is heard as hits;
- how accurate ahead and behind are, since they rest on the delays the phone reports.
- whether a wireless speaker is taken for headphones: the phone cannot tell them apart.

## S21. One look, everywhere

Tava has one style, called Pulse, on iPhone, iPad and Mac. `DESIGN.md` describes it and
`Tava/Support/DesignSystem.swift` holds every colour, measure and shared component.

- The ground is matte black in dark mode and paper in light mode. Text, data lines and the
  main action are ink. There are no cards, fills or shadows: hairline rules divide a page.
- Figures (the clock, a tempo, the streak, times) are light and monospaced. Section headings
  are small monospaced capitals.
- Colour appears only as the code of a skill area: a small block beside a row, a strip for a
  routine, a series in a chart. A switch that is on is red-orange, and a new best or a
  target reached is green. Nothing else is coloured.
- Today shows the week as a pulse plot: one line per day that rises where I practised, with
  the weekday on the left and the time on the right. Today's line is heavier, a day that
  reached the goal is ticked, and I can open a past day from its line.
- On iPhone "Play" stays above the tab bar. In a session the exercise, its clock
  and its tempo are the largest things on the screen, and Next is the widest button.
- How the day felt is five steps on one bar, from rough to great, and shows in the Journal
  as a signal strength. There are no emoji faces.
- A routine shows as a strip of skill codes, each as wide as its minutes. A session shows
  the same strip for what has been played and, in a routine, an outline for what is left.
- Navigation and controls are Apple's own: tab bar or sidebar, lists, switches,
  menus, steppers. Both appearances, larger text, VoiceOver and Reduce Motion keep working.

## S22. Everything happens where it is

Nothing in Tava opens in a sheet. The one screen that covers the app is the running
session on iPhone and iPad, because at the kit it should be the only thing there.

- Tapping a finished practice entry opens it under its own row: time, tempo, how it went and
  a note, with Delete and Done. Each change is saved as I make it. One entry is open at a
  time. This works the same on Today, on a day in the Journal and in an exercise's history.
- "Add practice" on a day unfolds a row there: exercise, when, how long, tempo, how it went.
  "Log it" adds it and "Cancel" folds the row away.
- The Journal has a date control. Picking a date opens that day, also a day with nothing in
  it yet, so I can check in or add practice for any past date. The arrow opens the selected
  date again. The plus button opens today with "Add practice" already unfolded.
- Choosing an exercise happens in the session itself. One field searches my library and
  names a new exercise: when I type a name nothing has, I pick its skill area and add it,
  and it starts. There is no separate form for a new exercise.
- In the Library, "New exercise" puts a name field at the top of the list. An exercise's
  name, skill area, target tempo and notes are edited on its own screen after "Edit".
- The exercise list takes the routine editor's place while I add a step. Picking an
  exercise or pressing Cancel brings the editor back.
- On an exercise or routine screen I can confirm or cancel deletion in place.
- When I finish, the session screen turns into its summary: the time, each exercise with
  its tempo, timing and any new best. "Done" leaves it. On the Mac the summary takes the
  session's place in the window.
- How an exercise went is asked in the summary, not while I play, on the same five-step bar
  as how the day felt: rough, shaky, okay, solid, tight. I can also set it later in the
  entry. Stars mark favourites only.
- On iPhone and iPad, Settings and the metronome are screens I go into and back out of.
- On iPhone and iPad, Today starts with today's session and my routines; the week
  and the check-in follow. "Play" stays pinned above the tab bar on iPhone.

## S23. Read the rudiment I am playing

Each of the 40 rudiments is written out the way a snare book writes it: one line, stems up,
beamed by the beat, accents, flams and drags as grace notes, a `z` on a buzz, a 3 over
triplets, and the sticking under every note.

- An exercise named after a rudiment, or after the starter set's name for one ("Paradiddle",
  "Double stroke roll"), shows its notation on its Library screen and in the session, under
  the tempo. The same on iPhone, iPad and Mac.
- An exercise without a written rhythm keeps its usual click grid and has no notation
  or hand figures. Calibration and tempo advice work for it too.
- VoiceOver reads the sticking, hand by hand.

## S24. See which notes I rush and which I drag

After Tava has listened to a rudiment, every note on the notation has a mark under it: left
of the note is ahead of the click, right is behind. Notes more than 10 ms out are marked in
the live colour with the number of milliseconds.

- The pattern starts with my first hit, on the nearest beat or half beat, and goes round
  from there. The note marks use the latest stretch at one tempo. A restart of the click
  starts the pattern again, even at the same tempo.
- Under the notation, each hand has its own figure, and a line says so when one hand lands
  8 ms or more after the other.
- The marks fill in while I play and stay on the exercise afterwards, in the session and on
  its Library screen, until the next take.
- A note needs three hits before it gets a mark. A hit half-way between two notes counts
  for neither.
- Headphones play the click a little late, wireless ones a lot. "Calibrate" asks me to play
  one hit on each beat at a steady tempo of 120 BPM or less, 24 times. Above 120 or during a
  tempo ramp it explains how to set a steady tempo first. Ahead and behind are measured from
  where I hear the click on those headphones. An uneven or ambiguous calibration leaves any
  existing correction in place and tells me to try again. "Redo" measures again and "Forget"
  drops it.
- On wireless headphones that are not calibrated Tava still shows how the notes and the
  hands sit against each other, but not against the click.

## S25. Be told what tempo to play next, and why

Tava reads the takes it has listened to for an exercise and says what to do next, with the
reason in a sentence.

- Three takes in a row at 80 or more at the same tempo: move up 4 BPM, never past my target.
  A take spanning multiple tempos breaks the run. Changing the click later leaves the score
  at the tempo heard. When this differs from the tempo reached, the summary shows both.
- Two takes in a row under 55 at the same tempo: drop back 8 BPM, never below 30.
- Otherwise stay, with how many tight takes are still missing.
- Tight at my target: it says so and leaves the target to me.
- When the last two takes at that tempo agree, it also names one thing to work on: the hand that trails,
  the note that is out, or that I sit ahead of or behind the click.
- In a session the advice sits under the notation with a button that sets the click to the
  advised tempo. On the exercise's Library screen it is the section "Next".
- Nothing is said about an exercise Tava has not listened to at a tempo.

## S26. Be guided through one seamless session

I put the phone on the stand, tap once, and play until it says "That's it."

- The click never stops between exercises. A voice names the next one and its tempo and counts
  it in on the beat. If the next exercise has another tempo, it is counted in at the new one.
- Every change lands on a bar line.
- The screen shows the exercise, its tempo, its notation with the note to play now lit, one
  thing to think about, how tight I am, and what comes next and when.
- Longer sessions come back to each exercise for another round. If round one was tight, round
  two goes up a step; if it was loose, it goes down.
- I never have to touch anything. If I want to: pause, skip, another minute, slower or faster.
  Resuming counts me in from the start of the round of the pattern.
- To me it is one session. In the journal each exercise is its own entry, with its own time,
  tempo and timing.
- The voice and the listening can each be turned off. Without headphones the session plays all
  the same and is not listened to.
- An exercise without notation says so and how to add its sticking.
- The time logged starts at the first bar, after the count-in.
- Starting another exercise by hand ends the guiding. What was played stays, and the session
  goes on by hand. If another device takes the session over, this one stops playing.
- Turning listening off closes the microphone at once.
- Closing the app ends the exercise no later than it would have ended.

## S27. Hear how good my flams are

- For an exercise with flams, Tava hears both strokes of each flam and shows the gap between them, how much it varies,
  and whether it is tight, medium or wide.
- It says one thing to do: even them out, even out the hands when one is wider, or bring the
  grace note down when it is as loud as the main note.
- Too few flams heard as two strokes gives no figure instead of a guess.
- The reading is in the session, its summary and the exercise's history.

Not yet known: how well a phone microphone hears the two strokes at a real kit. On recorded
snare samples 22 of 24 flams were heard as two, and 6 of 230 single strokes were wrongly.
The words "tight", "medium" and "wide" are ours (assumption): under 25 ms, to 45 ms, above.

## S28. Teach Tava my headphones

- In Settings I hold one side of the headphones against the phone's microphone. Tava plays
  a click, hears it leave them, and stores the delay under the headphones' name. It takes
  seconds and is done once for each pair.
- An uneven or missing click stores nothing and says what to try.
- Every pair Tava knows is listed with its delay and can be forgotten. Playing along to
  calibrate (S24) still works.
- There is no built-in list of models. No current, trustworthy figures were found, and the
  delay also depends on the phone and its software, so each pair is measured.

## S29. Be asked only when the answer matters

- After a guided session Tava may ask one question, and only when the session showed something it cannot explain and
  my answer would change the next plan: an exercise much looser than usual, one I cut short
  twice, one at the same tempo for three days with nothing measured, or two sessions stopped early.
- I answer with one tap and see at once what it changes. Leaving it unanswered is fine.
- Never more than one a day, and not the same thing again within ten days, answered or not.
- The summary shows where each exercise's tempo has been going and what comes next time.
- Answers stay on this device and are included in the export.

## S30. Change the tempo and the subdivision without putting the sticks down

I am at the kit with a stick in each hand and the click in my ears. The tempo is a little
too fast, or I want sixteenths under it. I want to fix that with a knuckle in one movement,
look back at the pad, and not have hunted for a small control.

- The tempo is a dial: a ring of ticks around the number, one tick to a BPM and a longer
  one at every ten. I put a finger anywhere on the dial and turn. Clockwise is faster. A
  quarter turn is about 22 BPM. The scale ends at 30 and at 300, and so does the dial.
- The number follows my finger. The click keeps its old tempo while I turn and takes the
  new one, from beat one, when I stop or let go. It never stutters on the way.
- On iPhone I feel a tick for each BPM and a stronger one on every ten.
- Plus and minus stay. A tap moves one BPM. Holding one goes to the next ten and then on in
  tens (123, 130, 140) until I let go.
- Tapping the number lets me type it. Set, or Return, takes it. Anything outside 30 to 300
  becomes the nearest end. Nothing typed, or Cancel, leaves the tempo as it was. Nothing
  opens over the screen.
- Tapping the beat, the trainer, the accents, the beats per bar and the coach's "set the
  click to the advised tempo" work as before (S1, S8, S25). Turning, stepping or typing
  ends a running trainer, as any change by hand does.
- The subdivision is a row of four small drawn notes under the dial: beats, eighths,
  triplets, sixteenths. One tap chooses one. Tapping the chosen one goes back to beats. The
  same row is on the Metronome screen and in a session.
- The same dial is on the Metronome screen and in a free or routine session. In a guided
  session a change counts the exercise in again, so there the tempo keeps its two buttons:
  a tap moves 2 BPM as before, holding goes in tens, and it is counted in once, when I let go.
- On the Mac I turn the dial by dragging, with the scroll wheel or two fingers on the
  trackpad while the pointer is over it. With the dial selected, the arrow keys move one
  BPM and ten with Shift, and typing digits starts the number.
- VoiceOver reads the dial as "Tempo, 120 beats per minute", adjustable up and down by one,
  with actions to go up or down ten and to type it. Each subdivision is a button that says
  whether it is chosen.
- With Reduce Motion the scale and the number change without sliding or rolling.

Acceptance, and how to show each:

| # | Given | When | Then | Shown by |
| --- | --- | --- | --- | --- |
| 1 | 120 BPM | the dial is turned a quarter turn clockwise | 142 or 143 BPM | `TempoTurn` unit test; simulator drag |
| 2 | 295 BPM | turned half a turn clockwise, then a little back | stops at 300, and comes down at once | unit test |
| 3 | 123 BPM | plus is tapped | 124 | unit test; simulator |
| 4 | 123 BPM | plus is held | 130, 140, 150 … while held | unit test; simulator |
| 5 | any | "999", "7", "" or "12a" is typed | 300, 30, unchanged, 12 → 30 | `TempoEntry` unit test |
| 6 | the click plays | the dial is turned through 20 BPM | the click is scheduled afresh once | `TempoSettle` unit test |
| 7 | triplets chosen | triplets is tapped | beats | unit test |
| 8 | Mac, dial selected | Shift-Up | next ten up | unit test of the step; by hand on the Mac |

Not yet known, and only a kit will say: whether 4° to a BPM is the right gearing, whether
the ticks can be felt through a stand, and whether a resting palm turns the dial by
mistake (assumption: no, because a turn needs a drag of several points).
