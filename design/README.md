# Tava in FigCraft

`tava.figcraft` holds the guided session: every screen and state from Today to the summary, on
iPhone, iPad and Mac, in dark and light. Open it in FigCraft 0.20.0 or later. The code is right
where the two differ.

| Page | What is on it |
| --- | --- |
| Guided session | The iPhone flow with a clickable prototype, the states that differ from it, headphones, and light mode |
| Components | The parts the screens are built from |
| iPad and Mac | The session on a stand, and Today on the Mac |
| Foundations | Colours and type |

Only the guided session is drawn. Journal, Library, Insights and the older session screens are not.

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

Most are drawn from the screenshots in `docs/screenshots/guided-*.png`. These have no screenshot
and are drawn from the code: the count-in, round two, the last exercise, paused, no headphones,
no notation, the click not starting, the answered question, and the headphone states other than
"learned". The session on the Mac is not drawn.

To look at a page without the app:

```sh
/Applications/FigCraft.app/Contents/MacOS/figcraft-cli render design/tava.figcraft -o page.png --page "Guided session"
```
