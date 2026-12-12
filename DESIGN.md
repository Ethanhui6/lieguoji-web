---
version: alpha
name: Brass Fretlight
description: "A lamplit rehearsal-room iOS style adapted for grand strategy: warm near-black obsidian canvas (#0B0A08), full-bleed live Metal map stage framed by subtle tungsten-brass hairlines, one luminous amber capsule (#F2B03D with #1A1205 ink) per screen for primary action, 18pt continuous charcoal cards (#151311 + 1pt #2D2924 hairline, zero muddy shadow), and a warm-parchment light mode companion (#F6F1E8)."
colors:
  primary: "#F2B03D"
  accent: "#1F6FEB"
  dark:
    canvas: "#0B0A08"
    surface: "#151311"
    raised: "#1F1C18"
    bar: "#12100E"
    hairline: "#2D2924"
    amber: "#F2B03D"
    brass: "#C9A24D"
    amber-ink: "#1A1205"
    text: "#F5F0E7"
    secondary: "#A69E91"
    tertiary: "#6E675D"
    chip-teal: "#3E7C8A"
    chip-bronze: "#8A6A3E"
    chip-rust: "#8F4B3B"
    cobalt: "#1F6FEB"
    fretboard: "#1D140D"
    binding: "#E9D9B4"
  light:
    canvas: "#F6F1E8"
    surface: "#FFFFFF"
    raised: "#EDE6DA"
    bar: "#FBF8F2"
    hairline: "#DDD5C7"
    amber: "#E09A1F"
    brass: "#A9832F"
    amber-ink: "#1A1205"
    text: "#1A1612"
    secondary: "#6B6358"
    tertiary: "#A0978A"
    chip-teal: "#3E7C8A"
    chip-bronze: "#8A6A3E"
    chip-rust: "#8F4B3B"
    cobalt: "#1F6FEB"
    fretboard: "#3A2A1C"
    binding: "#E9D9B4"
typography:
  screen-title: { fontFamily: TW-Kai-98_1, fontSize: 34px, fontWeight: 700, lineHeight: 1.1, letterSpacing: 1.2px }
  headline: { fontFamily: TW-Kai-98_1, fontSize: 30px, fontWeight: 700, lineHeight: 1.12, letterSpacing: 1.0px }
  figure: { fontFamily: TW-Kai-98_1, fontSize: 44px, fontWeight: 700, lineHeight: 1.0, letterSpacing: 0px }
  section: { fontFamily: TW-Kai-98_1, fontSize: 21px, fontWeight: 600, lineHeight: 1.15, letterSpacing: 0.8px }
  eyebrow: { fontFamily: TW-Kai-98_1, fontSize: 12.5px, fontWeight: 600, lineHeight: 1.0, letterSpacing: 1.4px }
  pill: { fontFamily: TW-Kai-98_1, fontSize: 17px, fontWeight: 600, lineHeight: 1.0 }
  row-title: { fontFamily: TW-Kai-98_1, fontSize: 15.5px, fontWeight: 600, lineHeight: 1.25 }
  body: { fontFamily: TW-Kai-98_1, fontSize: 15px, fontWeight: 400, lineHeight: 1.4 }
  meta: { fontFamily: TW-Kai-98_1, fontSize: 13px, fontWeight: 400, lineHeight: 1.3 }
  chip: { fontFamily: TW-Kai-98_1, fontSize: 12.5px, fontWeight: 600, lineHeight: 1.0 }
  tab: { fontFamily: TW-Kai-98_1, fontSize: 10.5px, fontWeight: 400, lineHeight: 1.0 }
rounded:
  card: 18px
  banner: 16px
  control: 12px
  bar: 5px
  hud: 22px
  sheet: 24px
  chip: 9999px
  pill: 9999px
  fab: 9999px
spacing:
  margin: 16px
  title-margin: 20px
  card-padding: 16px
  card-gap: 12px
  section-gap: 22px
  pill-height: 50px
  float-height: 62px
  progress-line: 3px
  tab-height: 56px
---

## Project overrides

- **App identity**: 《列国纪》 grand-strategy historical map simulator (iOS 17+ native SwiftUI + Metal).
- **Typography**: All UI copy uses bundled `TW-Kai-98_1` via `GiltTokens.Typography` / `Theme.*` (zero `.font(.system` calls per project quality gate), expressing hierarchy via size scale, tracking, warm ivory (`#F5F0E7`) vs warm stone (`#A69E91`) ink contrast, and `.monospacedDigit()` on dates, troop counts, and metrics.
- **Dark-first default**: Dark Obsidian (`obsidian` — `#0B0A08` canvas, `#151311` cards, `#2D2924` hairlines, `#F2B03D` Amber CTA with `#1A1205` label) is the primary designed default mode; Warm Parchment Light (`vellum` — `#F6F1E8` canvas, `#FFFFFF` cards, `#DDD5C7` hairlines) remains selectable in Settings alongside System follow.
- **Grand-strategy semantic accents**:
  - War / Alert / Destructive: Rust Cinnabar (`#D46252` dark / `#9E3629` light).
  - Peace / Maritime / Positive: Deep Teal (`#4CA3B0` dark / `#2E6673` light).
  - Economy / Heritage / Secondary Highlight: Antique Brass (`#C9A24D` dark / `#A9832F` light).
  - Utility / Quick Tool Accent: Cobalt (`#1F6FEB`).
- **60/120fps SwiftUI Motion Library (sourced from Stringers)**:
  - `film-exposure-transition`: seamless tungsten-amber darkroom lift from Splash straight onto the pre-rendered live Metal map + Title overlay (zero blank paper flash, zero 7s shader stall).
  - `metallic-glare-sweep`: subtle warm diagonal brass strip-light sweep on primary Amber capsules.
  - `liquid-glass-floating-tabbar`: translucent obsidian floating bottom dock with spring-animated illuminated lens indicator (`matchedGeometryEffect`).
  - `music-player-micro-controls`: `PlayPauseMorphShape` vector play/pause morph + tactile speed pill controls.
  - `dynamic-pill-toast-notification`: spring-expanding dynamic pill toast & herald banner with rubber-band swipe dismiss and dwell progress line.
  - `blur-scale-modal-dialog` & `multi-detent-spring-sheet`: damped spring modal/sheet choreography with interactive drag-to-dismiss and bending grabber.

# Design System: Brass Fretlight (iOS)

All dimensions are iOS points (front matter writes `px`; 1px = 1pt). Dark is the primary designed mode.

## 1. Visual Theme & Atmosphere

Brass Fretlight opens onto a warm obsidian studio frame (`#0B0A08`) — never blue-black, never sterile white — letting the full-bleed live Metal map glow like an illuminated cartographer's war table. Directly under major frames runs a **3pt amber progress/playback line**, and each primary screen offers **one unmistakable luminous Amber capsule (`#F2B03D`)** with deep `#1A1205` ink.

Cards are sculpted from `#151311` charcoal surfaces framed by a crisp **1pt `#2D2924` hairline** and `18pt` continuous corners — zero muddy shadows, zero nested boxes, zero stark white slabs covering the map.

## 2. Color Palette & Roles

- **Amber `#F2B03D` (Light `#E09A1F`)**: Primary CTA capsule, active tab highlight, play/resume button, progress fill, active switches and selected filter chips. Text on Amber is ALWAYS **Amber-Ink `#1A1205`**, never white.
- **Brass `#C9A24D` (Light `#A9832F`)**: Secondary pills, subtle trim rules, historical badges, deltas, and past-period bars.
- **Surfaces**: Canvas `#0B0A08`, Surface `#151311`, Raised `#1F1C18`, Bar `#12100E`, Hairline `#2D2924` (Light: `#F6F1E8`, `#FFFFFF`, `#EDE6DA`, `#FBF8F2`, `#DDD5C7`).
- **Text**: Primary `#F5F0E7`, Secondary `#A69E91`, Tertiary `#6E675D` (Light: `#1A1612`, `#6B6358`, `#A0978A`).
- **Semantic Chips**: Teal `#3E7C8A` (maritime/peace), Bronze `#8A6A3E` (economy/era), Rust `#8F4B3B` (war/difficulty), Cobalt `#1F6FEB` (utility tool).

## 3. Component & Surface Craft

- **Primary CTA Capsule**: 50pt height (`Capsule()`), Amber `#F2B03D` fill, `#1A1205` label, subtle `metallic-glare-sweep`, spring press (`0.95` scale).
- **Floating Obsidian HUD**: Translucent `#12100E` @ 88% over `.ultraThinMaterial`, 1pt `#2D2924` border + delicate top brass sheen, `22pt` / `Capsule` corners.
- **Cards & Sections**: `18pt` continuous radius, `#151311` fill, 1pt `#2D2924` stroke, `16pt` padding, `12pt` card gap, `22pt` section gap.
- **Touch Targets**: Every interactive button enforces `>= 44×44pt` hit area with spring physics and haptics.

## 39.5 版原生界面与动效约定

沿用卷首、舆图、原字库、章印、军标与面板中的操作。网页动效样例仅用于比较手势，视觉验收请对照同一设备、场景和缩放下的 iOS 实机或模拟器画面。不要用网页样例替换原生视图。

- 界面设烟墨金、白纸金线、青碧舆图与跟随系统。切换保留原有深浅色选择、当前世界与页面位置。采用 [Stringers 墨滴展开](https://stringers.io/motion/?m=ink-drop-circular-theme-flip) 的局部扩散思路，约 420 毫秒，连续选择以最后一次为准。开启减弱动态效果时短淡化。地图可独立切换彩色势力和青绿山水，保持镜头不动。
- 保留原有可调大小的军标。同国近邻可以在远景聚合显示，放大后展开，渲染层不可修改兵力或部队归属。
- 国家、军务、外交使用底部抽屉。参考 [多档拖动](https://stringers.io/motion/?m=multi-detent-spring-sheet) 和 [弹性接续](https://stringers.io/motion/?m=split-screen-elastic-sheet)，检查分档、下钻、返回、旋转和连续点击。不得牺牲查看地图、国家详情、外交关系和调度部队的能力。
- 储存管理应能列出存档、地图档位和剧本用量。清理时要说明受保护内容。真实历史和架空演义从剧本开局选择，是否亲自抉择单独设置。
