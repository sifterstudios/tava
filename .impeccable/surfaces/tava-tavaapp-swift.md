---
version: 1
slug: "tava-tavaapp-swift"
primary_target: "Tava/TavaApp.swift"
related_targets: []
---

# Tava app: all screens (iPhone, iPad, Mac)

Scope: every route of the native app: Today, the running session, Journal, Library, Insights, Metronome, Settings, Welcome, the widget and the Live Activity. There are no sheets: editing, adding, logging and the session summary happen in place (owner's decision, 31 December 2026). Mode: Operate.

Audience and job: serious drummers, at the kit (glance, one large target) and away from it (review, dense). Equal weight on iPhone, iPad and Mac.

Must stay: all behaviour and data, Apple's own navigation and controls, the radar wheel (no grades), Dynamic Type, VoiceOver, Reduce Motion, both appearances.

Decision history: the owner rejected Show bill, Method book and Apple standard, then picked from a second hand. "Line map" was recorded first by mistake and built for two commits; the owner corrected the pick to "Pulse" on 31 December 2026.

## Direction contract

THESIS: The app is its data. A drummer's practice is drawn as thin lines on a matte ground, the way a record sleeve can be nothing but a plot. Refuses the category default of rounded cards, tinted icon tiles and one accent colour.

OWN-WORLD: "Pulse", from Factory Records catalogue sleeves. Ground: matte black (dark) or uncoated paper (light). Ink is the opposite and does everything: text, data lines, the main action. No cards, fills or shadows: hairline rules are the only containers. Figures are light monospaced San Francisco; section headings are small monospaced capitals. Corners are 4 pt at most. Colour appears only as the code of a skill area (a small block, a strip, a chart series), plus live red-orange (a switch that is on, the recording dot, a hit off the mark) and green (a target reached, a new best, a rising tempo).

STORY: The drummer sees the week as a pulse plot and today's line growing, starts with one tap, plays against a clock and a tempo set in large light figures, and afterwards reads plain ruled logs and charts of what the hours did.

FIRST VIEWPORT (Today, iPhone): title and date; "Practise next" as ruled rows with a skill symbol and code each; the routines as code strips; then the streak as one large light figure beside today's time, and the week as a pulse plot, one line per day rising where practice happened, weekday on the left and time on the right, today's line heavier, with an hour axis and the goal on a thin track; the solid ink button "Start practice" pinned above the tab bar. The owner asked for the action first.

FORM: fused catalog challenger "Factory Records catalogue sleeve" (owner's choice). The world lends type, palette, density and the pulse plot; navigation and controls are the platform's. seed:849fb9613bcdbfae

SIGNATURE: the pulse plot. Stacked lines, one per day, flat where nothing happened. The same hand draws the timing lane in a session (each hit a tick against the click) and the charts. Motion: today's line grows as the session runs; nothing else moves for decoration.

FINISH: unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance
