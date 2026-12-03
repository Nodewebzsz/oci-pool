---
name: OCI-Pool Claude Light (iOS)
colors:
  surface: '#f5f0e8'
  surface-dim: '#e8e0d2'
  surface-bright: '#faf9f5'
  surface-container-lowest: '#ffffff'
  surface-container-low: '#faf9f5'
  surface-container: '#f5f0e8'
  surface-container-high: '#efe9de'
  surface-container-highest: '#e8e0d2'
  on-surface: '#141413'
  on-surface-variant: '#6c6a64'
  inverse-surface: '#181715'
  inverse-on-surface: '#faf9f5'
  outline: '#8e8b82'
  outline-variant: '#e6dfd8'
  surface-tint: '#cc785c'
  primary: '#cc785c'
  on-primary: '#ffffff'
  primary-container: '#f3e7df'
  on-primary-container: '#7a3f2b'
  inverse-primary: '#e5a48e'
  secondary: '#3f9b8a'
  on-secondary: '#ffffff'
  secondary-container: '#dfeee8'
  on-secondary-container: '#1f5a4f'
  tertiary: '#c98a3b'
  on-tertiary: '#ffffff'
  tertiary-container: '#f6ead9'
  on-tertiary-container: '#6e4716'
  error: '#c64545'
  on-error: '#ffffff'
  error-container: '#f4e3e0'
  on-error-container: '#7d2222'
  background: '#f5f0e8'
  on-background: '#141413'
  surface-variant: '#efe9de'
typography:
  display-lg:
    fontFamily: Inter
    fontSize: 30px
    fontWeight: '600'
    lineHeight: 36px
    letterSpacing: -0.02em
  headline-md:
    fontFamily: Inter
    fontSize: 22px
    fontWeight: '600'
    lineHeight: 28px
    letterSpacing: -0.015em
  title-md:
    fontFamily: Inter
    fontSize: 16px
    fontWeight: '600'
    lineHeight: 22px
    letterSpacing: -0.01em
  body-base:
    fontFamily: Inter
    fontSize: 14px
    fontWeight: '400'
    lineHeight: 20px
    letterSpacing: '0'
  body-bold:
    fontFamily: Inter
    fontSize: 14px
    fontWeight: '600'
    lineHeight: 20px
    letterSpacing: '0'
  label-mono:
    fontFamily: JetBrains Mono
    fontSize: 12px
    fontWeight: '500'
    lineHeight: 16px
    letterSpacing: 0.01em
  stat-lg:
    fontFamily: JetBrains Mono
    fontSize: 24px
    fontWeight: '600'
    lineHeight: 28px
    letterSpacing: -0.02em
rounded:
  sm: 6px
  DEFAULT: 10px
  md: 12px
  lg: 16px
  xl: 20px
  full: 9999px
spacing:
  unit: 4px
  xs: 4px
  sm: 8px
  md: 12px
  lg: 16px
  xl: 24px
  gutter: 12px
  margin-mobile: 16px
---

# Design System: OCI-Pool Claude Light (iOS)

## 1. Visual Theme & Atmosphere

OCI-Pool Claude Light translates a multi-tenant Oracle Cloud Infrastructure (OCI) operations workbench into a calm, warm, editorial iOS experience. Rather than mimicking noisy dark telemetry consoles, it wraps dense cloud operations—instance lifecycle controls, automated capacity grabbing, quota tracking, and live server metrics—inside a tactile warm-parchment palette inspired by Claude's refined workspace aesthetic.

The atmosphere is restrained, legible, and trustworthy for both quick glanceable monitoring and high-stakes actions like booting ARM instances or triggering rescue mode. Neutral icons keep navigation serene, while muted terracotta coral accents draw attention exclusively to primary actions, active navigation states, and key interactive highlights. Native iOS Human Interface Guidelines patterns—large navigation titles, inset grouped cards, frosted bottom tab bar, and bottom confirmation sheets—make complex cloud tooling effortless with one hand.

## 2. Color Palette & Roles

### Primary Foundation
- **Warm Parchment Canvas (`#f5f0e8`)**: Primary iOS viewport background and grouped list canvas.
- **Alabaster Card Surface (`#faf9f5`)**: Elevated content cards, grouped list rows, input surfaces, and frosted navigation bars.
- **Sandstone Muted Fill (`#efe9de`)**: Progress tracks, segmented control tracks, subtle active pill backgrounds, and secondary chips.
- **Warm Linen Border (`#e6dfd8`)**: Crisp 1px hairline card dividers and subtle component outlines; stronger variant (`#d9d0c1`) for focused inputs and sheet headers.

### Accent & Interactive
- **Claude Coral (`#cc785c`)**: Primary CTA buttons, active tab bar tint, brand mark fill, and selected controls.
- **Deep Terracotta (`#a9583e`)**: Pressed button state and high-emphasis coral text accents.
- **Soft Coral Wash (`#f3e7df`)**: Selected pill background, subtle active status highlights, and notification badges.

### Typography & Text Hierarchy
- **Charcoal Ink (`#141413`)**: Primary page titles, KPI numbers, instance names, and headings.
- **Warm Graphite (`#3d3d3a`)**: Standard body copy, list item labels, and form values.
- **Stone Gray (`#6c6a64`)**: Secondary metadata, region codes, timestamps, and subtitles.
- **Muted Sand (`#8e8b82`)**: Tertiary placeholders, section headers, and helper captions.

### Functional States
- **Sage Operational Green (`#4f9a63`)** on soft mint wash (`#e6f0e6`): Running instances, healthy tenants, active grabbing engine pulse dot.
- **Muted Teal (`#3f9b8a`)** on soft cyan wash (`#dfeee8`): Network quality, proxy pool, and IPv4/IPv6 badges.
- **Warm Ochre (`#c98a3b`)** on soft amber wash (`#f6ead9`): Free-tier quota warnings, capacity backoff retries, and stopped/pending alerts.
- **Brick Crimson (`#c64545`)** on soft rose wash (`#f4e3e0`): Error logs, failed boot attempts, and destructive actions (Terminate / Release IP).
- **Slate Blue (`#6b7f99`)** & **Dusty Violet (`#8a7396`)**: Informational API environment badges and AI assistant highlights.
- **Obsidian Terminal Surface (`#181715`)** with Warm Ivory text (`#faf9f5`): Dedicated embedded log snippets and OCID/SSH code blocks.

## 3. Typography Rules

### Hierarchy & Weights
- **Primary Sans (`Inter` / iOS SF Pro & PingFang SC)**: Clean humanist-geometric sans-serif for navigation titles, labels, and Chinese/English UI copy.
  - Large iOS Navigation Title: `30px` Semibold (`600`), tight tracking (`-0.02em`), line-height `1.2`.
  - Section / Sheet Headline: `20px–22px` Semibold (`600`), tracking `-0.015em`.
  - Card Title / Row Primary: `15px–16px` Semibold (`600`).
  - Body Copy: `14px` Regular (`400`), line-height `1.45`.
- **Technical Monospace (`JetBrains Mono`)**: Mandatory for all quantitative telemetry and cloud identifiers—KPI counters, CPU/Memory percentages, IPv4/IPv6 addresses, OCIDs, OCPU/RAM ratios (`4 OCPU · 24 GB`), latency (`ms`), and log lines—always rendered with `tabular-nums` alignment.

### Spacing Principles
- Generous breathing room between grouped sections (`20px–24px`), compact vertical alignment within metric cards (`8px–12px`) so multi-tenant operational density remains scannable on a 390px iPhone screen without visual clutter.

## 4. Component Stylings

### Buttons
- **Primary CTA**: Solid Claude Coral (`#cc785c`) fill, pure white (`#ffffff`) Semibold text, `10px–12px` corner radius, minimum `48px` touch height for full-width mobile CTAs.
- **Secondary / Tonal Button**: Sandstone fill (`#efe9de`) or Alabaster fill (`#faf9f5`) with `1px` Warm Linen border (`#d9d0c1`) and Charcoal Ink text.
- **Destructive Button**: Soft rose wash (`#f4e3e0`) with Brick Crimson text (`#c64545`), or solid crimson only inside confirmation dialogs.

### Cards & Grouped Containers
- iOS inset grouped cards rendered in Alabaster (`#faf9f5`) over Warm Parchment (`#f5f0e8`) with `1px` Warm Linen borders (`#e6dfd8`), `14px–16px` corner radius, and whisper-soft ambient shadow (`0 1px 2px rgba(20,20,19,0.06)`).
- Internal card padding of `14px–16px` with crisp hairline dividers (`#e6dfd8`) between list rows.

### Navigation
- **Top Bar**: Native iOS large title navigation header that collapses smoothly on scroll, paired with a compact live "Engine Running" pill (pulsing Sage Green dot + mono status) and trailing utility icon buttons (notification bell, quick theme toggle).
- **Bottom Tab Bar**: 5-tab native translucent iOS tab bar (`#faf9f5` at 92% opacity with subtle blur and `1px` top border `#e6dfd8`). Icons use clean single-stroke outlines in Stone Gray (`#6c6a64`) and switch to Claude Coral (`#cc785c`) when active.

### Inputs & Forms
- Alabaster (`#faf9f5`) input boxes with `1px` Warm Linen border (`#d9d0c1`), `10px` radius, `44px–48px` touch height, clear top labels, and Claude Coral focus ring.
- Scenario time-window selectors and shape filters use tactile pill capsules (`rounded-full`) transitioning from `#efe9de` to `#cc785c` with white text when selected.

### Domain-Specific Components
- **Status & Spec Badges**: Pill-shaped tinted chips combining a `6px` status dot with concise mono text (e.g., `RUNNING`, `ARM 1:6`, `FREE TIER`).
- **Telemetry & Sparkline Cards**: Clean white/alabaster cards with bold tabular KPI numbers, thin progress bars on `#efe9de` tracks, and restrained line charts in Claude Coral and Sage Green.
- **Terminal Log Preview**: High-contrast `#181715` rounded block (`12px`) with `JetBrains Mono` syntax-colored levels (`INFO`, `WARN`, `ERROR`).

## 5. Layout Principles

### Grid & Structure
- Target flagship baseline: **iPhone 13 Pro Max (`428 × 926pt`, @3x `1284 × 2778px`)** with standard iOS Notch status bar safe area (`47pt` top inset — never Dynamic Island) and `34pt` bottom Home Indicator safe area.
- 2-column KPI metric grids (`12px` gutter) above single-column full-width operational cards and inset grouped lists, taking advantage of the extra `38pt` width over compact iPhones to display cloud specs, regions, and IPv4 addresses without awkward wrapping.
- Horizontal `16px` page margins across all screens.

### Whitespace Strategy
- Strict `4px` base grid (`8px` tight element gap, `12px` card grid gutter, `16px` container padding, `20px` section spacing).
- Minimum `44×44pt` hit areas for every interactive icon, row action, and filter chip.

### Alignment & Visual Balance
- Left-aligned text hierarchy with right-aligned monospace values, badges, and chevrons (`>`) inside grouped rows.
- Primary actions anchored cleanly at card footers or sticky bottom action bars above the tab bar / safe area.

## 6. Design System Notes for Stitch Generation

### Language to Use
- Warm parchment iOS cloud operations interface, restrained editorial clarity, inset grouped alabaster cards with hairline borders, calm terracotta coral accents, crisp monospace technical readouts, native iOS tab bar and large navigation titles.

### Color References
- Warm Parchment canvas `#f5f0e8`, Alabaster cards `#faf9f5`, Warm Linen hairline border `#e6dfd8`, Charcoal Ink `#141413`, Claude Coral accent `#cc785c`, Sage Green `#4f9a63`, Warm Ochre `#c98a3b`, Brick Crimson `#c64545`.
