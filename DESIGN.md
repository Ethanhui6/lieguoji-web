---
version: alpha
name: Gilt Frontispiece
description: "A bookish, almost chrome-free iOS reading style: a pure white page, soft charcoal text set in a sturdy transitional serif, a pale-gold line-art shield emblem opening every book, a two-line drop-cap chapter numeral, and tiny teal italic footnote letters. Gold is only ever a hairline; teal is only ever something you can tap."
colors:
  primary: "#3A3F42"
  accent: "#62A5C0"
  light:
    canvas: "#FFFFFF"
    bar: "#F8F8F6"
    ink: "#3A3F42"
    secondary: "#6F7578"
    tertiary: "#9C9FA0"
    hairline: "#E3E2DD"
    gold: "#C8BB93"
    gold-deep: "#A8996A"
    teal: "#62A5C0"
    mark: "#F3ECD3"
  dark:
    canvas: "#141516"
    bar: "#1B1C1D"
    ink: "#E6E4DE"
    secondary: "#A4A6A4"
    tertiary: "#6E7172"
    hairline: "#2C2D2E"
    gold: "#A99C74"
    gold-deep: "#C8BB93"
    teal: "#7DBAD3"
    mark: "#3A3524"
typography:
  drop-cap: { fontFamily: Charter, fontSize: 70px, fontWeight: 400, lineHeight: 1.0 }
  book-title: { fontFamily: Charter, fontSize: 23px, fontWeight: 400, lineHeight: 1.2, letterSpacing: 0.8px }
  section-italic: { fontFamily: Charter Italic, fontSize: 21px, fontWeight: 400, lineHeight: 1.3 }
  reading: { fontFamily: Charter, fontSize: 21px, fontWeight: 400, lineHeight: 1.57 }
  figure: { fontFamily: Charter, fontSize: 30px, fontWeight: 400, lineHeight: 1.1 }
  caps-label: { fontFamily: Charter, fontSize: 14px, fontWeight: 400, lineHeight: 1.2, letterSpacing: 1.3px }
  superscript: { fontFamily: Charter, fontSize: 11.5px, fontWeight: 400, lineHeight: 1.0 }
  note-letter: { fontFamily: Charter Italic, fontSize: 11.5px, fontWeight: 400, lineHeight: 1.0 }
  welcome: { fontFamily: SF Pro, fontSize: 23px, fontWeight: 600, lineHeight: 1.2, letterSpacing: 0.5px }
  nav-title: { fontFamily: SF Pro, fontSize: 17px, fontWeight: 500, lineHeight: 1.0, letterSpacing: 0.2px }
  meta: { fontFamily: SF Pro, fontSize: 12.5px, fontWeight: 400, lineHeight: 1.3 }
  tab: { fontFamily: SF Pro, fontSize: 10px, fontWeight: 500, lineHeight: 1.0 }
  monogram: { fontFamily: Snell Roundhand, fontSize: 27px, fontWeight: 400, lineHeight: 1.0 }
rounded:
  card: 4px
  note-card: 6px
  bar: 0px
  device: 22px
  dots: 9999px
spacing:
  margin: 30px
  nav-height: 46px
  line-height: 33px
  paragraph-indent: 28px
  emblem-width: 110px
  emblem-height: 150px
  emblem-to-title: 52px
  section-gap: 26px
  row-height: 60px
---

## Project overrides (《列国纪》 iOS Historical Grand Strategy)

- **Typography (`TW-Kai-98_1`)**: The app uses its single bundled calligraphic Chinese typeface `TW-Kai-98_1` everywhere (zero `.font(.system)` calls). Hierarchy follows Gilt Frontispiece's unbolded editorial ethos via size contrast, airy letter-spacing, ink step (`ink` → `ink2` → `inkSoft`), `mark` highlight washes, and baseline-aligned smaller unit suffixes inside `EditorialValueText`.
- **Dual appearance (Game-Adapted Light + Dark)**:
  - **Light (`vellum` · 金线宣卷)**: Follows Gilt Frontispiece's exact printed palette (`#FFFFFF` folio card canvas, `#F8F8F6` bar/sheet paper, `#3A3F42` soft charcoal ink, `#6F7578` secondary, `#9C9FA0` tertiary, `#E3E2DD` 1pt hairline, `#C8BB93` 1pt pale-gold line-art ornament, `#A8996A` gold-deep fills/labels, `#62A5C0` interactive teal + accessible `#2E6A83` `tealInk` for small interactive labels, `#F3ECD3` diluted-gold mark wash).
  - **Dark (`obsidian` · 青岩金卷)**: Pairs Gilt Frontispiece's exact dark tokens (`#141516` canvas, `#1B1C1D` bar, `#E6E4DE` warm ivory ink, `#A4A6A4` secondary, `#6E7172` tertiary, `#2C2D2E` hairline, `#A99C74` gold rim, `#7DBAD3` teal, `#3A3524` mark) with **Obsidian Mist** map HUD glass: subtle cool glacier-slate radial rim mist, `.ultraThinMaterial` dark smoked tint, directional `0.9pt` ice-white rim light, and zero muddy drop shadows.
- **Grand-strategy semantic colors**: Alongside Gilt Frontispiece's ornamental gold (strictly 1pt hairlines/progress rules — never a solid button fill or shadowed) and interactive teal (active underlines, radial glow arcs, tappable cues), retain deep archival oxblood-cinnabar `Theme.seal` (`#8A2B26` light / `#C45A50` dark) for imperial seals, warfare, and destructive actions (> 6.5:1 with warm ivory `Theme.onAccent` `#FBF9F4`), and restrained celadon `Theme.jade` (`#2F5D4E` light / `#66A891` dark) for peace/maritime cues.
- **Single Source of Truth (`GiltTokens.swift` + `GiltMotion.swift` + `GiltComponents.swift`)**: All colors, `TW-Kai-98_1` typography roles, squared architectural radii (`chip = 4`, `card = 4`, `note = 6`, `control = 6`, `hud = 8`, `sheet = 18`), spacing (`pageMargin = 20`, `navHeight = 46`, `minTouch = 44`), 60fps Stringers spring curves, deduplicated haptics, and reusable Gilt components live in these three files; `AppTheme.swift` and `PaperUI.swift` forward directly to them so old and new UI layers never diverge.
- **Squared Architectural Geometry (Print sheets × Floating map strips)**: Reading sheets, cards, segmented controls, and inline chips adopt Gilt Frontispiece's crisp architectural corners (`4pt` / `6pt`) with 1pt hairline rules and zero nested glass cards; floating HUD strips over the live Metal map converge to a sleek `8pt` continuous radius (eliminating oversized `Capsule()` pills and `20pt` decks), and drawers use `18pt` continuous corners.
- **60fps Spring Physics & Haptics Everywhere**: Every interactive button uses `GiltSpringButtonStyle` (`.giltStandard` / `.giltPrimary` / `.giltRow` / `.giltSubtle`) with instant press compression, Stringers spring rebound, and deduplicated tactile feedback; page navigation uses interruptible `GiltTransitions.pageSlide` + `GiltMotion.pagePush`; dangerous actions use `GiltHoldConfirmButton` and archive lists support `GiltSwipeRow`; appearance changes play the `InkSpreadShape` circular ripple veil (honoring `accessibilityReduceMotion`).

# Design System: Gilt Frontispiece (iOS)

All dimensions are iOS points (front matter writes `px`; 1px = 1pt). Reference device: iPhone 17 Pro, 402pt wide. Sample product: **Candlewick**, a reader for the classics.

## 1. Visual Theme & Atmosphere

Gilt Frontispiece is the first page of a well-made hardback, translated to a phone. The canvas is uncompromising white (`#FFFFFF`); the text is not black but a soft charcoal (`#3A3F42`), which is what makes the page feel printed rather than rendered.

That ornament is the **frontispiece emblem**: a 110 × 150pt shield drawn entirely in 1pt pale-gold line (`#C8BB93`) — a cabin between two pines, a fan of rays behind it, pond ripples filling the pointed base. It sits centred above the book title with a long 52pt pause beneath, the way a title page breathes. Small shields with a single ultralight glyph mark other books on the shelf.

The second signature is the **drop-cap numeral**: chapter numbers (and, on the stats page, the headline figure) are set 70pt tall, spanning exactly two lines of text which wrap around them. Third: **marginal apparatus** — raised sentence numerals in ink and tiny italic footnote letters in teal (`#62A5C0`) sprinkled through the paragraph.

**Key Characteristics:**
- Pure white page, soft charcoal `#3A3F42` serif text at 21pt / 33pt leading, ragged right, 30pt margins
- Gold 1pt line-art shield emblem, never filled, never shadowed
- Two-line drop-cap numeral with text wrapping around it
- Superscript numerals in ink; italic footnote letters in teal
- Centred all-caps serif book title (tracking +0.8); left-aligned italic section heading
- Teal is the only interactive colour; gold is ornamental hairline only
- Squared corners (4–6pt) and 1pt rules instead of cards and shadows

## 2. Color Palette & Roles

### Ink
- **Ink** `#3A3F42`: all reading text, titles, drop caps, selected tab, toolbar ellipsis.
- **Secondary** `#6F7578`: italic bylines, captions, chart values.
- **Tertiary** `#9C9FA0`: unselected tabs, percentages, timestamps.

### Surfaces
- **Canvas** `#FFFFFF` — the page, nav bar, note card.
- **Bar** `#F8F8F6` — tab bar only.
- **Hairline** `#E3E2DD` (1pt) — bar edges, row separators, chart baseline, progress track.

### Ornament & accent
- **Gold** `#C8BB93`: emblem strokes, script monogram, the one outlined card per screen, onboarding call-to-action text, past chart bars.
- **Gold deep** `#A8996A`: progress fill, emblem glyphs at small sizes (for legibility).
- **Teal** `#62A5C0`: nav title + chevron, footnote letters, "Continue", chapter positions, today's chart bar. If it is teal, it is tappable or current.
- **Mark** `#F3ECD3`: highlighter wash behind a selected sentence — a diluted gold, never yellow.

Contrast: Ink on Canvas 10.6:1; Secondary on Canvas 4.8:1. Gold and Teal are below 3:1 on white and are therefore reserved for ornament, large labels and redundant affordances — never for body copy.

## 3. Typography & Hierarchy

| Role | Font | Size | Weight | Tracking | Use |
|---|---|---|---|---|---|
| Drop cap | Charter | 70pt (3.35× body) | 400 | 0 | Chapter numeral / headline figure, spans 2 lines |
| Book title | Charter | 23pt | 400 | +0.8 | All caps, centred under emblem |
| Section italic | Charter Italic | 20–21pt | 400 | 0 | Left-aligned pericope / section heading |
| Reading | Charter | 21pt | 400 | 0 | Body, 33pt leading, 28pt paragraph indent |
| Figure | Charter | 30pt | 400 | 0 | Stat numerals with italic 14pt caption |
| Caps label | Charter | 14–16pt | 400 | +1.3 | Group heads, shelf titles |
| Superscript | Charter | 11.5pt | 400 | 0 | Sentence numerals, raised 0.36em |
| Note letter | Charter Italic | 11.5pt | 400 | 0 | Teal footnote markers a, b, c |
| Nav title | SF Pro | 17pt | 500 | +0.2 | Teal, with 12pt chevron |
| Meta | SF Pro | 12–14pt | 400/500 | +0.2 | Captions, links, percentages |
| Monogram | Snell Roundhand | 27 / 46pt | 400 | 0 | Gold "Cw" mark |

Principles: the serif is the content, the sans is the furniture. Never bold the serif — hierarchy comes from size, caps + tracking, and italics. Emphasis inside reading text is the Mark wash, not weight.

## 4. Component & Surface Craft

- **Emblem**: 110 × 150 unit shield (flat top, vertical sides to y112, point at y149). Inside, clipped: 17 rays from a hidden sun, a shallow shoreline arc, staggered ripple rows, two three-tier pines, a cabin with chimney, door and four-pane window. Stroke 1pt (0.8pt at ≤ 68pt tall). Mini variant: double outline + one ultralight SF Symbol.
- **Nav bar**: 46pt, white, 1pt bottom rule. Left gold script monogram; centre teal title + chevron; right ink ellipsis.
- **Tab bar**: `#F8F8F6`, 1pt top rule, five 22pt light icons with 10pt labels; selected = Ink, others Tertiary. No pills, no tints.
- **Outlined card** (continue reading): 1pt Gold stroke, 4pt radius, 18pt padding, no fill, no shadow; one per screen.
- **Note card**: white, 1pt Gold stroke, 6pt radius, shadow `black 8% / r16 / y6`; teal italic letter hanging left of 15.5pt serif note; light-weight action glyphs right-aligned.
- **Shelf row**: 60pt; mini emblem 28 × 38, caps title + italic author, teal position + tertiary percent; rule starts at the text edge.

## 5. Layout, Spacing & Rhythm

- Reading margin 30pt both sides; everything on text screens aligns to it.
- Emblem 24pt below the nav bar; title 52pt below the emblem; italic section 20pt below; text 6pt below that.
- Body leading is a strict 33pt grid; the drop cap occupies two rows (66pt) and indents those rows by its own width + 0.6em.
- Centre only the emblem, book title and onboarding copy; all else is flush left.

## 6. Data, Media & Interactive States

- **Bars**: 8pt-wide square-ended columns on a 1pt hairline baseline; past days Gold, today Teal with teal value above; future days a 3pt hairline stub. Values in 13pt serif, weekday initials in 11pt sans.
- **Progress**: 1pt hairline track with a 2pt Gold-deep fill — a ruled line, not a bar.
- **Figures**: three 30pt serif numerals with italic captions, separated by 44pt vertical hairlines.
- **Highlight**: Mark wash across words and the spaces between them; superscripts stay unwashed.
- **Pressed**: teal elements drop to 60% opacity; rows gain a `#F8F8F6` fill. No scale effects.

## 7. Do's & Don'ts

**Do**
- Open every book with the gold emblem and leave the long white pause beneath it.
- Wrap the first two lines around the drop-cap numeral; keep the 33pt leading exact.
- Use teal for anything tappable and nothing else.
- Keep corners nearly square and separations to 1pt rules.

**Don't**
- Don't use pure black text, bold serif, or justified text.
- Don't fill the emblem, add gradients to it, or let gold become a button background.
- Don't introduce a third accent colour, coloured tab tints, or status reds/greens.
- Don't use photos or multi-colour illustrations; ornament is line only.
