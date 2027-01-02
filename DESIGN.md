---
name: Tava
description: Pulse. A drummer's practice drawn as thin ink lines on a matte ground, with colour only as the code of a skill area.
colors:
  ground-light: "#F3F2EE"
  ground-dark: "#0B0B0C"
  well-light: "#E6E5E0"
  well-dark: "#1A1A1B"
  ink-light: "#121212"
  ink-dark: "#EDEDEA"
  on-ink-light: "#F3F2EE"
  on-ink-dark: "#0B0B0C"
  mark-light: "rgba(18, 18, 18, 0.52)"
  mark-dark: "rgba(237, 237, 234, 0.52)"
  secondary-light: "#5E5E5B"
  secondary-dark: "#A6A6A2"
  rule-light: "#C6C5BE"
  rule-dark: "#3A3A3C"
  live-light: "#D8431F"
  live-dark: "#FF5A36"
  gain-light: "#207936"
  gain-dark: "#5FD38A"
  code-warmup-light: "#D9480F"
  code-warmup-dark: "#FF9F5A"
  code-rudiments-light: "#1098AD"
  code-rudiments-dark: "#5AC8C8"
  code-technique-light: "#5F3DC4"
  code-technique-dark: "#8F8CFF"
  code-grooves-light: "#E03131"
  code-grooves-dark: "#FF6B6B"
  code-fills-light: "#C2255C"
  code-fills-dark: "#FF7EB6"
  code-independence-light: "#2F9E44"
  code-independence-dark: "#6BD68A"
  code-reading-light: "#8D6E4A"
  code-reading-dark: "#C9A27A"
  code-repertoire-light: "#1C5FD6"
  code-repertoire-dark: "#6FA8FF"
  code-improvisation-light: "#B38109"
  code-improvisation-dark: "#F2C94C"
  code-other-light: "#6F6F6A"
  code-other-dark: "#9A9A95"
typography:
  figure:
    fontFamily: "SF Mono, ui-monospace, monospace"
    fontSize: "84px"
    fontWeight: 300
  figure-inline:
    fontFamily: "SF Mono, ui-monospace, monospace"
    fontSize: "20px"
    fontWeight: 400
  title:
    fontFamily: "SF Pro, system-ui, sans-serif"
    fontSize: "28px"
    fontWeight: 600
  headline:
    fontFamily: "SF Pro, system-ui, sans-serif"
    fontSize: "17px"
    fontWeight: 600
  row-title:
    fontFamily: "SF Pro, system-ui, sans-serif"
    fontSize: "17px"
    fontWeight: 500
  body:
    fontFamily: "SF Pro, system-ui, sans-serif"
    fontSize: "17px"
    fontWeight: 400
  supporting:
    fontFamily: "SF Pro, system-ui, sans-serif"
    fontSize: "15px"
    fontWeight: 400
  footnote:
    fontFamily: "SF Pro, system-ui, sans-serif"
    fontSize: "13px"
    fontWeight: 400
  section-label:
    fontFamily: "SF Mono, ui-monospace, monospace"
    fontSize: "12px"
    fontWeight: 500
    letterSpacing: "1px"
  caption-mono:
    fontFamily: "SF Mono, ui-monospace, monospace"
    fontSize: "12px"
    fontWeight: 400
  step-word:
    fontFamily: "SF Mono, ui-monospace, monospace"
    fontSize: "11px"
    fontWeight: 400
rounded:
  radius: "4px"
spacing:
  tight: "4px"
  small: "8px"
  medium: "12px"
  large: "16px"
  section: "24px"
  row-inset: "16px"
  row-inset-mac: "8px"
components:
  button-main:
    backgroundColor: "{colors.ink-light}"
    textColor: "{colors.on-ink-light}"
    typography: "{typography.headline}"
    rounded: "{rounded.radius}"
    padding: "10px 16px"
    height: "44px"
  button-quiet:
    textColor: "{colors.ink-light}"
    typography: "{typography.headline}"
    rounded: "{rounded.radius}"
    padding: "10px 16px"
    height: "44px"
  button-icon:
    textColor: "{colors.ink-light}"
    rounded: "{rounded.radius}"
    padding: "0px"
    height: "44px"
  field-well:
    backgroundColor: "{colors.well-light}"
    textColor: "{colors.ink-light}"
    typography: "{typography.body}"
    rounded: "{rounded.radius}"
    padding: "8px"
  code-block:
    backgroundColor: "{colors.code-rudiments-light}"
    width: "14px"
    height: "6px"
  code-strip:
    height: "6px"
  line-meter:
    backgroundColor: "{colors.ink-light}"
    height: "3px"
  level-step:
    backgroundColor: "{colors.ink-light}"
    textColor: "{colors.secondary-light}"
    typography: "{typography.step-word}"
    height: "56px"
  section-label:
    textColor: "{colors.secondary-light}"
    typography: "{typography.section-label}"
  pinned-action:
    backgroundColor: "{colors.ground-light}"
    padding: "8px 16px"
---

# Design System: Tava

This file describes the system as built. The source of every value is
`Tava/Support/DesignSystem.swift` (colours, measures, type helpers, shared components),
`Tava/Support/Theme.swift` (layout helpers, lists, hover), `Tava/Support/Platform.swift`
(sizes that differ between a finger and a pointer) and `Tava/Features/EntryEditing.swift`
(in-place editing). Where this file and the code differ, the code is right and this file
needs updating.

Every colour has a `-light` and a `-dark` value in the frontmatter. In code each pair is one
token (`Color(light:dark:)`) that follows the system appearance. Component tokens in the
frontmatter point at the `-light` values; each one swaps to its `-dark` twin. Sizes are in
points, written as `px`. Type sizes are the iOS defaults of each text style at the standard
text size; the app uses text styles, so they follow Dynamic Type and the Mac's own sizes.

## Overview

**Creative North Star: "A record sleeve that is nothing but its data"**

The style is called Pulse. The header of `DesignSystem.swift` states it: a matte ground,
thin lines of ink, light monospaced figures, and colour only as the small code of a skill
area. The ground is matte black at night and uncoated paper by day. Ink is the opposite
of the ground and does all the work: text, data lines and the one main action.

There are no cards. A page is divided by hairline rules, and a group of content is a
`Panel`: padding and one rule above it. Density follows where the drummer is. At the kit
there is one glance and one large target: the exercise, its clock and its tempo are the
largest things, and the way onwards is the one solid button. Away from the kit the same
parts sit closer: ruled logs, charts and a three-column desk on the Mac.

Navigation and controls are the platform's own: tab bar or sidebar, lists, switches,
menus, pickers, date pickers. Pulse lends type, colour, density and the pulse plot. It
does not redraw what Apple already draws.

**Key Characteristics:**
- One ground, one ink, per appearance. No cards, no shadows, no gradients.
- Hairline rules are the only containers.
- Figures are light and monospaced. Section headings are small monospaced capitals.
- Colour means a skill area. Two signals besides: live and gain.
- One corner radius (4 pt). One solid button per screen.
- The pulse plot is the signature: one line per day, flat where nothing happened.
- Editing happens where the thing is. Nothing opens in a sheet.
- iPhone, iPad and Mac share one language and get their own layouts.

## Colors

Two neutrals that swap between appearances, five supporting tones cut from them, two
signals, and ten skill-area codes.

### Primary
- **Ink** (`Color.tavaInk`, `ink-light` / `ink-dark`): text, data lines, symbols, the fill of the main action, the filled part of a meter or a five-step bar, chart marks. It is also the tint, so the system's own buttons and links draw in ink (`tavaContentStyle()`).
- **On ink** (`Color.tavaOnInk`, `on-ink-light` / `on-ink-dark`): the label of the main action only. It has the ground's value: the ground showing through the ink.

### Secondary
- **Live** (`Color.tavaLive`, `live-light` / `live-dark`): something happening now or off the mark. In the code: a switch that is on (set once in `tavaContentStyle()`), the recording dot in the session bar, and a hit outside ±10 ms in the timing lane. It is used on marks, never on text.
- **Gain** (`Color.tavaGain`, `gain-light` / `gain-dark`): a new best or a target reached. In the code: "+N" beside an exercise in the session summary, "Target N" with a tick once the tempo reaches it, and the tempo change line in Insights when it is not negative. It may colour that short text and its symbol.

### Tertiary
The skill-area codes, from `ExerciseCategory.color`. Each is the same in every list, strip and chart. A code marks; it never colours text.

| Skill area (title) | Token pair | Symbol (SF Symbols) |
| --- | --- | --- |
| Warm-up | `code-warmup-*` | `flame` |
| Rudiments | `code-rudiments-*` | `hand.raised.fingers.spread` |
| Technique | `code-technique-*` | `bolt` |
| Grooves | `code-grooves-*` | `waveform` |
| Fills | `code-fills-*` | `sparkles` |
| Independence | `code-independence-*` | `arrow.triangle.branch` |
| Reading | `code-reading-*` | `book` |
| Songs (`repertoire`) | `code-repertoire-*` | `music.note.list` |
| Improvisation | `code-improvisation-*` | `wand.and.stars` |
| Other | `code-other-*` | `circle.grid.2x2` |

### Neutral
- **Ground** (`Color.tavaGround`, `ground-*`): the page behind everything, on every screen and window, behind pinned headings and the pinned action.
- **Well** (`Color.tavaWell`, `well-*`): a field or a track set into the ground. Used for text fields and the timing lane. Not a card colour.
- **Secondary** (`Color.tavaSecondary`, `secondary-*`): supporting text: a reason, a unit, a caption, a section label, an axis label.
- **Mark** (`Color.tavaMark`, `mark-*`, ink at 52 %): outlines of supporting buttons, the unfilled steps of a five-step bar, disclosure chevrons, the meter of a group that is not the finding.
- **Rule** (`Color.tavaRule`, `rule-*`): hairlines, the unfilled part of a track, the rings of the skill wheel. Decorative only: nothing has to be read from it.

### Named Rules
**The Code Rule.** Colour appears only as the code of a skill area: a block beside a row, a strip for a routine or a session, a meter in that area's row. The only other colour is live and gain, and each has one meaning. If a new element wants a colour and is neither a skill area, live nor gain, it is ink.

**The Marks Not Text Rule.** A skill code never colours text, and it never appears without its symbol or name beside it. In the light appearance several codes are near 3:1 on the ground (computed from the token values), which is enough for a mark and not for words.

**The Ground Through Ink Rule.** Solid ink is reserved for the main action. Its label is the ground value. Nothing else is filled with ink except data: a bar, a meter, a step.

## Typography

**Display Font:** SF Mono, light (the system monospaced design, `Font.figure(_:)`)
**Body Font:** SF Pro (the system sans, through text styles)
**Label/Mono Font:** SF Mono (the system monospaced design, through text styles)

**Character:** The interface speaks in the platform's sans and the data speaks in monospace. A light monospaced figure reads as a measurement, and its digits do not jump as it counts.

### Hierarchy
- **Figure** (light 300, monospaced, fixed size): the number a screen is about, set with `Font.figure(size)`. Sizes in use: 84 for the exercise clock in a session, 72 for the session total in the summary, 64 for the tempo in `TempoDial`, 56 for the streak, 34 for the tightness score, 28 for today's time. The two largest carry `minimumScaleFactor(0.6)` and one line.
- **Inline figure** (regular, monospaced, `title3`): a figure among others: the value in `StatFigure`, the day number in a Journal row.
- **Title** (semibold, `title`, `title2` or `title3`): the exercise name in a session (`title`), a Mac pane heading (`title2` bold), the picker heading and prompts (`title3`). Screen titles are the navigation bar's own.
- **Headline** (semibold, `headline`): the label of a main action, a point heading on Welcome, "day streak".
- **Row title** (medium, `body`): the name in a log row, a routine row, a line of the plan.
- **Body** (regular, `body`): field labels and plain rows.
- **Supporting** (regular or semibold, `subheadline`, `footnote`, `caption`): reasons, empty notes, footers, in `tavaSecondary`. Labels of supporting buttons are `subheadline` semibold.
- **Section label** (medium, monospaced `caption`, uppercase, tracking 1, `tavaSecondary`, header trait): the heading of a section, set with `sectionLabel()`. In a form or list header use `formHeading()`, which is the same and adds 12 pt above on the Mac.
- **Monospaced caption** (regular, monospaced `caption`; bold for today): the facts line under a log row (time, BPM, timing, rating), the weekday and time beside a pulse line, the timing line in an editor (`footnote`), a history row (`subheadline`), the value in a `ValueStepper` (`body`).
- **Step word** (monospaced `caption2`, bold when chosen): the word under each step of the five-step bar, and the hour axis of the pulse plot.

### Named Rules
**The Measurement Rule.** A number that was measured or counted is monospaced. The number a screen is about uses `Font.figure`; a line of facts uses the monospaced design of a text style. A running number inside a sans sentence (a clock in a bar, a percentage, "form 72 · 9 days") keeps the sans face with `.monospacedDigit()`.

**The Legend Rule.** A section heading is `sectionLabel()` and nothing else: no bold sans heading, no icon tile, no coloured heading. It is the only uppercase text in the app besides the weekday beside a pulse line.

**The Sticking Rule.** An exercise's notes are monospaced (`.body.monospaced()`, `.callout.monospaced()` in a session), so the small l of a grace note cannot be read as a capital I.

## Layout

Spacing has six names in `Metric`. The code comment says views use these names and never a number of their own.

| Name | Value | Use |
| --- | --- | --- |
| `Metric.tight` | 4 | Inside a tight group: a symbol and its label, two lines of one row |
| `Metric.small` | 8 | Between the parts of one row or control |
| `Metric.medium` | 12 | Between rows of one group; the vertical padding of a log row |
| `Metric.large` | 16 | Section padding, the page's side margin, the gap between panels |
| `Metric.section` | 24 | Between groups on a page; the wide page margin; Settings padding on the Mac |
| `Metric.rowInset` | 16 (8 on the Mac) | The side inset of a list row, matching the platform's own rows |

Control sizes that differ by platform come from `Platform`, not from a view:

| Helper | Finger (iOS) | Pointer (Mac) |
| --- | --- | --- |
| `Platform.minimumTarget` | 44 | 30 |
| `Platform.buttonPadding` (vertical, in an action button) | 10 | 2 |
| `Platform.actionWidth` (a pinned main action) | full width | 220 |
| `Platform.actionHeight` | 36 | 26 |
| `Platform.height(touch, mac:)` | the touch value | the given value, 26 by default |

Page shells:
- **Dashboards** (Today on iPhone and iPad, Insights): `DashboardScrollView`. Content is at most 1100 wide and centred. It goes to two columns when the size class is regular and the width is at least 720 (scaled with text size). The top scroll edge is hard on iOS, because solid ink charts ghost through a soft edge.
- **Lists and detail screens** (Journal, Library, a day, an exercise, a routine): `PanelList` with `.readableWidth()`, a centred column of at most 720.
- **Session**: a centred column of at most 640, or 1100 in two columns (clock left, tempo right, 24 apart) on a wide screen. The guided session uses 1280 in two columns (tempo left, notation right) with text at least at the first accessibility size, because a tablet stands on the far side of the kit. The summary is 640. The exercise chooser in the session cover or routine editor is at most 720 wide.
- **Metronome**: a centred column of at most 560.
- **Today on the Mac**: a desk of three columns, each scrolling on its own: the week and routines (250 to 320), today's plan or the session in the middle ruled off by vertical hairlines (at least 420, takes spare width), the check-in and today's entries (240 to 300). The main window is at least 1280 by 700.
- **Journal and Library on the Mac**: `TwoPane`, a 360 list beside the selected item, with the item's name as a `title2` bold heading above a 720 column.
- **Settings on the Mac**: a 600 wide column form, as tall as its content.

A phone pins the screen's one large action above the tab bar with `pinnedAction()`. On iPhone and iPad, Today starts with the planned session and the routines; the week and the check-in follow. On the Mac the week leads its column.

## Elevation & Depth

Flat. There are no shadows, no gradients and no blur in the app's content. Depth is not used to group anything: a rule above a group is the whole container. The only tonal step is the well, one shade off the ground, for a text field or a track. On the Mac a hovered row gets ink at 10 % in a well shape and a selected row ink at 18 %.

### Named Rules
**The Rule Is The Container Rule.** A group of content is closed off from the one above by a hairline and nothing else. No card, no fill behind a group, no shadow, no border around it.

**The Clean Cut Rule.** Anything pinned over scrolling rows (a section heading, the pinned action) carries the ground behind it, so rows are cut at an edge and never show through.

## Shapes

- **One radius.** `Metric.radius` is 4, continuous, through `Surface.well`. It is the corner of a button, a field and a well. Nothing is rounder. There are no capsules or pills.
- **Square data.** Code blocks, strips, meters, five-step bars, mood bars and timing ticks are plain rectangles with no radius.
- **Circles are data points only.** The beat dots of the metronome (18 accented, 11 normal, an 11 outline for a silent beat) and the 8 pt points of the skill wheel. A circle is never a container, a badge or an avatar. The tempo dial is a scale bent round, not a circle: it is drawn as ticks alone, with no outline and no fill.
- **Strokes.** `Metric.hair` 1: a rule, a button outline, the outline of a step not yet played, a dashed target line. `Metric.line` 1.5: a data line. `Metric.liveLine` 2.5: the data line that is now (today in the pulse plot) and the series line of a chart. Line joins are round.

## Components

### Containers
There are four, and no fifth.
- **`Rule`**: a 1 pt hairline in `tavaRule`, full width, hidden from accessibility. For a vertical division use a 1 pt wide rectangle in the same colour, as `SessionDesk` does.
- **`Panel`**: a group on the ground. 16 pt padding above and below, full width, leading aligned, a `Rule` on top. Pass `ruled: false` for the first group under a bar, which already has an edge above it. A panel usually opens with a `sectionLabel()`.
- **`TitledSection(title)`**: a list section whose header is the section label with the ground behind it.
- **`PanelList`**: a `List` drawn on the ground. On iOS each row gets the ground as its background and `tavaRule` separators. On the Mac rows are left as the plain list draws them. Pair it with `.readableWidth()`, which hides the list's own background and sets the plain style.

### Buttons
`ActionButtonStyle` has three ranks. All share the 4 pt corner, a semibold label, a minimum height of `Platform.minimumTarget`, 70 % opacity and 98 % size while pressed, 35 % when disabled, and 86 % on hover on the Mac. The press shows at once; only the release is eased (`Motion.press`).
- **Main** (`.buttonStyle(.action)`): solid ink, label in on-ink. Padding 16 horizontal and `Platform.buttonPadding` vertical. The label is usually `headline` in a frame of `minHeight: 36` (or `Platform.actionHeight`).
- **Quiet** (`.buttonStyle(.actionQuiet)`): a 1 pt outline in `tavaMark`, label in ink, same padding.
- **Icon** (`.buttonStyle(.actionIcon)`): the outline with no padding; the label sets the size. 44 by 36 (28 by 26 on the Mac) in a `ValueStepper`, 56 square (36 on the Mac) beside `TempoDial`.
- **`pinnedAction()`**: wraps the one action pinned under a scrolling page: 16 and 8 padding, full width, the ground behind it and a rule on top. Use it inside `.safeAreaInset(edge: .bottom)`.
- **`secondaryAction()`**: a supporting action inside content. On iPhone and iPad it stays the system's plain text button in ink. On the Mac it takes the quiet outline, because the system would draw a rounded grey button.

**The One Solid Rule.** One solid ink button per screen: Start practice on Today, Next in a session, Done on the summary, Practise now on an exercise, Log it in the logging row, Start on the metronome. Everything else is an outline or plain. In a session the click's Start and Stop are outlines for this reason.

### Skill codes
- **`CodeBlock(color:)`**: a 14 by 6 rectangle in the area's colour, hidden from accessibility. Never on its own: it sits under a symbol or beside the area's name.
- **`SkillSymbol(category:size:)`** (in `Theme.swift`): the area's SF Symbol in ink with its code block directly under it, spoken as the area's name. Default size 28; 22 on the skill wheel, 20 in a Journal row.
- **`CodeStrip(parts:)`**: the exercises of a routine or a session in order, 6 pt high, each as wide as its share of the time, with gaps of at most 3. A part not yet played is a 1 pt outline in its colour. It is spoken as the list of area names, and when Differentiate Without Colour is on the names are written under it. A strip of one part is not drawn: it would be a bar of colour.
- **`LogRow(isLast:category:)`**: a row of a log: `SkillSymbol`, the content, 12 pt vertical padding, a rule under it unless it is the last of its group.
- **`EntryRow`** (in `TodayView.swift`): the standard content of a log row: the name in medium `body`, then a monospaced caption line with the time, the tempo, `TimingLabel` and `LevelGlyph`, and a chevron in `tavaMark` that turns when the row is open.
- **`ExerciseRow`**: the same shape for the Library and the picker: symbol, name, a caption with the last and target tempo, and an ink star for a favourite. Stars mark favourites only.

### The five-step bar
- **`LevelPicker(level:title:label:)`**: five steps on one bar, filled in ink up to the chosen one and `tavaMark` beyond it. Each step is a 6 pt bar (10 pt when chosen) with a word under it in monospaced `caption2`, bold and ink when chosen. Each step is at least 56 high (44 on the Mac). Tapping the chosen step clears it. At accessibility text sizes the steps stack. It gives selection feedback on iOS.
- **`LevelGlyph(level:)`**: a chosen step shown small beside other figures: five 4 by 10 bars, 2 apart, ink up to the level and `tavaMark` beyond.
- A Journal row uses the same `LevelGlyph` for mood. VoiceOver reads the mood label for the chosen level.

**The Five Steps Rule.** `LevelPicker` is the only rating and mood control. How the day felt uses `Mood.title` (Rough, Low, Okay, Good, Great); how an exercise went uses `Rating.title` (Rough, Shaky, Okay, Solid, Tight). There are no stars for rating, no faces and no sliders.

### In-place editing
- **`FieldRow(label:)`**: one line of an editor: what it is on the left, its control on the right, at least 44 high (30 on the Mac). At accessibility text sizes the control goes under the label.
- **`ValueStepper`**: minus, the value in monospaced `body` (at least 64 wide), plus. The same control on every platform, so an editor in a list row looks the same under a finger and a pointer. Holding a button repeats. It falls back to the value above the buttons when narrow, and is one adjustable element to VoiceOver. A value that can be absent shows an "Add ..." quiet button instead, and an icon button with `xmark` to remove it.
- The **field well** uses `.fieldWell(focused:)` with 8 pt padding on `tavaWell` in `Surface.well`. Tapping anywhere in the well focuses the field. A field that is a row's own value (a name, the day's note) stays plain with no well.
- **`EntryRows(entries:now:)`**: the entries of a day on Today and in the Journal, oldest first. A finished entry opens under its own row when chosen, one at a time, with a rule between entries.
- **`EntryEditFields(entry:onClose:)`**: the editor of a finished entry: When, Time, Tempo, the measured timing if any, "How did it go?" with a `LevelPicker`, a note in a well, then Delete entry and Done as quiet buttons. Each change is saved as it is made.
- **`LogPracticeFields(day:onClose:)`**: the row that logs practice after the fact, unfolded where it sits in the day: Exercise, When, Time, Tempo, the `LevelPicker`, then Cancel (quiet) and Log it (main).
- **`ExerciseFields(exercise:)`**: an exercise's name, skill area, target tempo and notes, shown at the top of its own screen after Edit.
- **`NewExerciseRow(name:showsName:onCreate:)`**: adds an exercise from a name alone: the skill-area picker and a quiet "Add" button. The picker's search field doubles as the name field.
- **`ConfirmDeleteRow`**: deletion asks its second question in the same row, with Cancel and the destructive action as quiet buttons.
- **`StepperField`** (Settings only): the system stepper with its name and value; in a Mac column form the name is the label.

**The In Place Rule.** Nothing opens in a sheet, a popover or an alert. An editor unfolds under its row. A new exercise is named at the top of its list. The exercise chooser replaces the session controls or routine editor until a choice or Cancel brings them back. Editors confirm deletion in the row. The one cover in the app is the running session on iPhone and iPad, because at the kit it should be the only thing there. On the Mac the session and its summary take the middle of the Today window. The system's own menus, pickers and date pickers are left as they are.

### The tempo dial
- **`TempoDial(bpm:isArc:onChange:)`** (in `TempoDial.swift`): the tempo as a ring of ticks around the figure, with minus and plus beside it as icon buttons. One tick to a BPM in `tavaMark` (8 pt, a hairline), a longer one at every ten in ink (16 pt, `Metric.line`), and a fixed index at the top in ink (`Metric.liveLine`, round cap). A full turn is 90 BPM (4° to a BPM), so the tens close the ring evenly. The scale turns under the index and ends where `Metronome.bpmRange` ends. The ring is 248, 216 or 184 across, whichever fits between the buttons.
- **Turning.** A drag anywhere on the dial turns it about its centre, clockwise for faster; the middle quarter of the radius is ignored. On the Mac the scroll wheel and the trackpad turn it while the pointer is over it, and with the dial selected the arrow keys move one BPM, ten with Shift.
- **The number follows the hand; the click follows the rest.** While the tempo moves the dial shows it, and `onChange` gets it once, 180 ms after the last movement or when the finger lifts (`TempoSettle`). The click is scheduled afresh for each tempo it is given, so it is given one.
- **Buttons.** A tap is one BPM. A hold goes to the next ten and on in tens every 0.4 s (`TempoStepButton`, `TempoStep`).
- **Typing.** Tapping the figure turns it into a field in the same place, with a number pad on iPhone and iPad. Minus and plus become Cancel (`xmark`) and Set (`checkmark`) until it is done. A number outside the range becomes the nearest end.
- **`isArc`** shows the top 62 % of the same ring. Use it where the tempo shares a phone screen with something else that must stay in sight: the session, under its clock. The Metronome screen and the wide session use the whole ring.
- On iPhone each BPM passed by hand is a selection tick, and each ten a medium impact.
- **`SubdivisionPicker`**: four drawn notes in a row (`SubdivisionGlyph`: a quarter, two eighths, a triplet with its 3, four sixteenths), each a target 56 wide (44 on the Mac) and `Platform.minimumTarget` high. The notes grow with the text size, up to double. The chosen one is ink with a `Metric.liveLine` bar under it; the others are `tavaSecondary`. One tap chooses; a tap on the chosen one goes back to beats. It sits directly under the dial.

**The One Dial Rule.** A tempo the drummer sets while playing is a `TempoDial`. A tempo among other fields of an editor stays a `ValueStepper`. In the guided session a change counts the exercise in again, so the tempo there keeps two `TempoStepButton`s (a tap is 2 BPM, a hold goes in tens and is handed on once, on release).

### The pulse plot (signature)
- **`PulseLine(values:)`**: a `Shape`. Values are amplitudes from 0 to 1, evenly spaced. The line sits on a baseline 1 pt above the bottom and rises where a value is above zero.
- **`Stats.dayPulse(samples, day:)`**: the values of one day: 54 buckets from 06:00 to midnight, each the share of that bucket spent practising. Time before 06:00 folds into the first bucket.
- **A day's row** (`DayPulse` in `TodayView.swift`): the weekday in monospaced uppercase `caption`, the line 22 high, then the day's time in monospaced `caption` and a tick if the goal was reached. Past days are ink at 60 % and `Metric.line`; today is full ink and `Metric.liveLine`; a future day is a flat line at 30 % with no values. Each row is at least `Platform.minimumTarget` high and opens that day. Column widths scale with text size.
- **The hour axis** (`PulseAxis`): 06, 12, 18, 24 in monospaced `caption2` under the lines. It is left out at accessibility text sizes, where the rows stack and share no axis.
- The week's seven rows, the axis and a `LineMeter` of today against the goal make the position panel on Today.

**The Measured Peak Rule.** Every rise in a pulse line comes from logged practice. `Stats.dayPulse` is the only source of values; a day with no practice is a flat line and a future day gets no values. Do not smooth, animate in, or pad a line to make it look fuller.

### Meters and charts
- **`LineMeter(value:color:)`**: a 3 pt track: the filled part in ink (or a skill colour in that area's row), the rest in `tavaRule`, with a 1 pt sliver of ground between them. Used for today against the goal, time left in a routine step, form against 100 and an area's share of time.
- **`StatFigure(title:value:)`**: a caption in `tavaSecondary` over a monospaced `title3` value, with 12 pt padding. Used in a grid on Insights (two columns, four when wide) and in a row on an exercise.
- **Charts** (Swift Charts): marks are ink. Time is `BarMark`. A series is a `LineMark` at `Metric.liveLine`, monotone, round cap, with `PointMark`s (symbol size 28) when there are 40 points or fewer. A target is a dashed hairline `RuleMark` (dash 4, 4) in `tavaSecondary` with a `caption2` label. The value axis is on the leading side with about four marks. Use `dayAxis(from:through:)` for dates. Heights in use are 160 to 200. Every chart has an accessibility label and a spoken value.
- **Skill wheel** (`SkillWheelChart`): a radar. Four rings and the spokes are hairlines in `tavaRule` (inner ones at 50 %); the shape is ink at 30 % with a 2 pt ink outline and 8 pt ink points; each spoke is labelled with a `SkillSymbol` and the area's name. It shows no grades or ranks.
- **Timing lane** (`TimingLane`): a well 44 high. The band a tight player stays inside is ink at 14 %, the click is a 2 pt line of ink at 50 % in the middle, and each hit is a 4 pt tick: ink within ±10 ms, live outside. Older ticks get shorter; they do not fade.
- **Notation** (`NotationView`): a rudiment drawn in a Canvas on one hairline: ink heads and 1.5 pt stems, 3 pt beams by the beat, accents, grace notes and tuplet numbers in ink, sticking letters in monospaced caption, secondary. With a take, a second hairline carries one mark per note: a bar 8 high running left (ahead) or right (behind) of the note's tick, 30 ms at full length; ink within ±10 ms, live outside, with the milliseconds under it in live. 100 high, 138 with marks.
- **`TimingLabel`**: `waveform.path` and the score in ink, in a row of facts.

### The guided session (signature)

The page belongs to what is played now. From the top: the session as a strip of skill codes that fills, the exercise, its tempo as the largest figure, the beats of the bar, the notation, one cue, the timing. What comes next and three controls are pinned at the bottom, with Pause as the one solid button.

- **Motion follows the sound.** The lit beat, the light on the note (`Playhead`) and the count are read from the audio clock, moved by the delay of the headphones. Nothing moves on a timer of its own.
- The count-in takes the tempo's place in the skill colour. Between exercises the title rises 24 pt and fades (`AnyTransition.nextExercise`, `Motion.page`). With Reduce Motion it only fades. The controls under the finger change faster than the page (`Motion.quick`).
- A figure that is not known yet keeps its place, dimmed, so nothing jumps when it arrives.
- At accessibility text sizes the controls are symbols alone, with names for VoiceOver.

### Navigation and platform
- **Tabs**: a system `TabView` with `.sidebarAdaptable`: a tab bar on iPhone, a sidebar on iPad and Mac. The platform draws titles, toolbars, back buttons, search, swipe actions, menus, segmented pickers, sliders, Settings steppers and switches. Routine minutes and the trainer target use `ValueStepper`. The subdivision is the app's own row of drawn notes, because a segmented control of four words took a full row and named the notes instead of showing them. Pulse adds only the ink tint and the live colour for a switch that is on.
- **The Mac sidebar is deliberately unstyled.** `tavaStyle(sidebar: true)` sets the window's ground and toolbar background and leaves the sidebar to the system. Ink forced onto it would make the selected item's label vanish into its own highlight. Each tab's content takes `tavaContentStyle()` and the plain list style for itself.
- **Mac windows**: Settings is the system's column form (`SettingsForm`, `Form` with `.formStyle(.columns)`), with `formHeading()` headers. The metronome is its own window. On iPhone and iPad both are screens pushed from Today.
- **Rows that select**: `PaneLink` pushes on iPhone and iPad and selects into the detail pane on the Mac.
- **Hover** (Mac only): `hoverRow(isSelected:)` for a row in a list and `hoverPanelRow()` for a tappable row in a panel. Both draw the 10 % ink well inside the row, so pointer movement never changes the list's own row background.
- Tap the **session bar** above the tabs or along the bottom of the Mac window to reopen the session. It shows the exercise name, total played time and a live dot or pause symbol. In free practice, Next pauses the clock while the chooser is open.
- **Empty states**: the system's `ContentUnavailableView`, on the ground.

### Accessibility the code enforces
- **Contrast.** `tavaSecondary` is the darkest tone allowed for small supporting text: about 5.8:1 on the ground in light and 8.0:1 in dark, and above 5:1 on the well (computed from the token values). `tavaMark` is for outlines and marks; `tavaRule` is decorative and is hidden from accessibility.
- **Colour never alone.** A code block is hidden from accessibility and always sits with a symbol or a name that carries the meaning. `CodeStrip` speaks its areas and writes them out under Differentiate Without Colour. A reached goal is a tick, a new best is "+N" with an arrow, a hit off the mark is also a position.
- **Dynamic Type.** Interface text uses text styles. Rows that sit side by side (`FieldRow`, `LevelPicker`, `NewExerciseRow`, a pulse row, the streak header, the session's controls) check `dynamicTypeSize.isAccessibilitySize` and stack instead. Widths that hold text use `@ScaledMetric`. `ViewThatFits` picks a narrower arrangement for steppers and beat dots.
- **Reduce Motion.** Every animation goes through `Motion`, which drops movement and keeps fades when the setting is on (see Motion). A view never passes an animation of its own. The tempo dial's scale and figure are the one exception for now: they pass `reduceMotion ? nil : animation` themselves.
- **VoiceOver.** Composite rows are one element with a label and a value. The tempo dial is one adjustable element, "Tempo, 120 beats per minute", with actions for the next ten up or down and for typing. Section labels carry the header trait. An entry row says Expanded or Collapsed and what a tap does.
- **Targets.** A control is at least `Platform.minimumTarget` high.

## Motion

Motion in Tava is an instrument's, not a toy's. It answers a touch, shows where something went, or lets a measurement settle, and then it is over. Nothing bounces, nothing loops for decoration, and nothing delays an action: what comes in can be used while it arrives.

There are two kinds of motion, and they never mix.

**Motion that follows the sound.** The lit beat, the light on the note (`Playhead`), the count-in and the session strip are read from the audio clock on every frame (`TimelineView(.animation)` and a `Canvas`). They have no duration and no curve, and they are not in `Motion`.

**Motion that follows the hand or the app.** Eight named motions in `Motion` (`DesignSystem.swift`). A view names one; it never writes a duration or a curve.

| Motion | Time | Curve | Use |
| --- | --- | --- | --- |
| `press` | 0.14 s | ease-out | A button letting go. Pressing down is not animated |
| `quick` | 0.16 s | ease-out | A mark arriving or leaving: a tick, a hint, the controls of a session, the exercise chooser taking the session's place |
| `swap` | 0.22 s | ease-out | Content swapped where it stands: a session turning into its summary, a label, weather that fills in |
| `step` | 0.26 s | spring, no bounce | What a hand steps: a bar of the five steps, a number under a stepper |
| `unfold` | 0.32 s | spring, no bounce | What opens, closes or makes room: an editor under its row, the plan reflowing, a row moving to Archived |
| `page` | 0.35 s | cubic-bezier(0.23, 1, 0.32, 1) | One exercise giving way to the next |
| `settle` | 0.40 s | spring, no bounce | A measurement finding its new value: `LineMeter`, a line of the pulse plot, the skill wheel |
| `draw` | 0.60 s | cubic-bezier(0.77, 0, 0.175, 1) | A line drawn once: the mark on the welcome, a finished session's strip |

How to use them:
- `view.motion(.unfold, value: x)` in place of `animation(_:value:)`, and `withMotion(.unfold) { … }` in place of `withAnimation`. Both honour Reduce Motion.
- `rolls(number)` and `rolls(on:)` for a figure that changes: the digits roll up or down with the value.
- `AnyTransition.nextExercise(reduced:)` for the name of an exercise, in the guided session and in free practice alike.
- `arrives(order)` for the rows of a page shown once (a summary, the welcome): each row follows the last by 40 ms, at most 8 steps. The figure the page is about is there from the start.
- `drawnIn(after:)` for a line drawn from its leading edge, once.
- A swap between whole screens (chooser, session, summary) needs a container of its own (`ZStack`) with the animation on the container. As the root of a `NavigationStack` it cuts, and an animation on the call that changes the state can show an empty frame before the journal catches up.

What stays still, and why:
- **The clock, the tempo and the count.** They are read at a glance. Their digits are replaced, never blended or rolled.
- **A hit.** A tick in the timing lane and a mark under a note are where they are at once: up to sixteen arrive each second, and each is a measurement.
- **Lists.** Rows of the Journal, the Library and the chooser do not stagger or fade in. Searching filters at once.
- **Charts.** A chart is redrawn for a new period, not morphed: bars for other days are other bars. The skill wheel is the exception, because its eight spokes are the same eight.
- **Tabs, keyboard shortcuts, the Mac's pane selection and hover.** Used many times a day, so they answer at once.
- **A pulse line on appearing.** It settles only when the practice behind it changed.

Under Reduce Motion `step`, `unfold`, `settle` and `draw` happen at once, `page` becomes a cross-fade, and the fades stay, because they still say what happened. Rolling figures stop rolling and the recording dot stops pulsing.

Haptics (iPhone) mark what the hand did without a second look: a step of a stepper or of the five steps, pause and resume, another minute, a tempo step in a guided session, a new exercise, a finished session, a saved routine, a calibration that worked or failed, and the question before a deletion.

## Do's and Don'ts

### Do:
- **Do** take every colour from `Color.tava…` or `ExerciseCategory.color`, every gap from `Metric`, and every finger-or-pointer size from `Platform`.
- **Do** start a new group with `Panel` and a `sectionLabel()`, and a new list with `PanelList`, `TitledSection` and `.readableWidth()`.
- **Do** show a skill area with `SkillSymbol`, or a `CodeBlock` next to the area's symbol and name.
- **Do** set the number a screen is about with `Font.figure`, and a line of facts in the monospaced design of a text style.
- **Do** give a screen one `.action` button and make the rest `.actionQuiet`, `.actionIcon` or `secondaryAction()`.
- **Do** pin a phone screen's main action with `pinnedAction()` inside a bottom safe-area inset.
- **Do** use `TempoDial` for a tempo set while playing, and put `SubdivisionPicker` directly under it.
- **Do** edit in place: `FieldRow` lines under the row, `ValueStepper` for a number, `LevelPicker` for how it went, a well for free text, and save on each change.
- **Do** stack side-by-side rows at accessibility text sizes.
- **Do** animate with `motion(_:value:)`, `withMotion`, `rolls` and the transitions in `DesignSystem.swift`, and name the purpose of the motion in a comment.
- **Do** add `hoverRow()` or `hoverPanelRow()` to a row that can be clicked on the Mac.
- **Do** leave navigation, lists, menus, pickers, switches and the Mac sidebar as the platform draws them.

### Don't:
- **Don't** draw a card: no fill, border or shadow around a group. The rule is the only container.
- **Don't** use colour for anything but a skill code, live or gain. No accent colour, no tinted icon tiles, no coloured headings.
- **Don't** colour text with a skill code, or show a code without its symbol or name.
- **Don't** round anything more than 4 pt. No capsules, no pills, no circular containers.
- **Don't** open a sheet, a popover, an alert or a confirmation dialog. The running session on iPhone and iPad is the one cover.
- **Don't** add a second solid button to a screen.
- **Don't** rate with stars, faces or a slider. Stars mark favourites only. Don't show letter grades or anything that reads like a game rank.
- **Don't** draw a `CodeStrip` of one part: it would be a bar of colour.
- **Don't** put a peak in a pulse line that was not measured.
- **Don't** force ink onto the Mac sidebar: the selected item's label vanishes into its highlight.
- **Don't** fade old data into its track; shorten it, as the timing lane does.
- **Don't** let rows show through a pinned heading or action: give it the ground.
- **Don't** animate for decoration. Today's line grows because the session runs; a number rolls because it changed.
- **Don't** write a duration, a curve or `withAnimation` in a view, and don't let anything bounce.
- **Don't** animate what follows the sound from a timer, and don't animate a hit, a clock digit or a tempo figure.
- **Don't** redraw a control the platform already has.
