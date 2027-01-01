# Tava in FigCraft

`tava.figcraft` holds the guided session: its screens from Today to the summary and a selection of
its states. The iPhone is drawn in full, in dark, with four screens in light. The iPad has one
session screen and the Mac has Today. Open it in FigCraft 0.20.0 or later. The code is right where
the two differ.

| Page | What is on it |
| --- | --- |
| Guided session | The iPhone: a clickable session, leaving and pausing it, the coach's question, other states, headphones, longer sessions, and light mode |
| Components | The parts the screens are built from |
| iPad and Mac | The session on a stand, and Today on the Mac |
| Foundations | Colours and type |

Only the guided session is drawn. Its options menu, the session on the Mac, Journal, Library,
Insights and the older session screens are not.

## The prototype

- **Play it through** is one session of ten minutes with every exercise in it. Each frame moves on
  by itself, as the session does. Skip moves on at once, one exercise at a time. Minimise, Pause,
  Resume and Finish work too.
- **One question** starts at the summary and follows both answers to the plan they lead to.
- There are four endings: played through, finished early, one skip, and everything skipped. Other
  mixes of waiting, skipping and pausing end on the nearest of these, so their times can differ.
- A skip into round two of Paradiddle keeps its tempo. Only playing up to it raises it, as in the app.
- The count-in is drawn for the start and after a pause, not between exercises. The buttons for
  tempo, length and another minute do nothing.
- Clocks, strips and minutes in rows 1 to 4 are worked out with the rules of `SessionPlan.swift`.
  The largest text, and rows 6 and 7, are from screenshots, each from a session of its own.

## Changing it

- **Dark or light:** set the mode of the `Theme` variables on a frame.
- **Skill area:** set the mode of the `Skill area` variables on a row or a screen part. Its colour
  and its symbol both follow.
- **Colours** are those of `Tava/Support/DesignSystem.swift`. Change them in the variables.
- **Notation** is drawn with the measures of `NotationView.swift`, as vectors.

## Fonts

Text uses `System Font`, which is San Francisco on a Mac. The figures use Geist Mono in place of
SF Mono, because FigCraft does not list the SF Mono that macOS keeps for itself. Shapes of digits
differ slightly from the app. Without Geist Mono installed they fall back to another font.

## Where the screens come from

Rows 5 to 7, the coach's question, the largest text and the two wide screens are drawn from the
screenshots in `docs/screenshots/guided-*.png`, except the headphone states other than "learned".
The rest have no screenshot and are drawn from the code: the ten-minute session, minimised, paused,
both answers, no headphones, no notation, the click not starting, and the last exercise.

To look at a page without the app:

```sh
/Applications/FigCraft.app/Contents/MacOS/figcraft-cli render design/tava.figcraft -o page.png --page "Guided session"
```
