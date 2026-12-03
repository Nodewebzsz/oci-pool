---
name: OCI-Pool Classic Dark (iOS)
colors:
  surface: '#060a0d'
  surface-dim: '#040709'
  surface-bright: '#151c21'
  surface-container-lowest: '#060a0d'
  surface-container-low: '#0d1216'
  surface-container: '#151c21'
  surface-container-high: '#1e252a'
  surface-container-highest: '#262f36'
  on-surface: '#f6f9fb'
  on-surface-variant: '#8d9398'
  inverse-surface: '#f8fafd'
  inverse-on-surface: '#0c1217'
  outline: '#5d646a'
  outline-variant: '#232a2f'
  surface-tint: '#35c177'
  primary: '#35c177'
  on-primary: '#040c06'
  primary-container: '#003b15'
  on-primary-container: '#7ee6ac'
  inverse-primary: '#1f8a52'
  secondary: '#00b6be'
  on-secondary: '#010c0c'
  secondary-container: '#003a3f'
  on-secondary-container: '#72e6ec'
  tertiary: '#ef852e'
  on-tertiary: '#0f0703'
  tertiary-container: '#511a00'
  on-tertiary-container: '#ffb87d'
  error: '#f05653'
  on-error: '#1a0404'
  error-container: '#590a0e'
  on-error-container: '#ff9d9a'
  background: '#060a0d'
  on-background: '#f6f9fb'
  surface-variant: '#1e252a'
typography:
  display-lg:
    fontFamily: Inter
    fontSize: 28px
    fontWeight: '700'
    lineHeight: 34px
    letterSpacing: -0.02em
  headline-md:
    fontFamily: Inter
    fontSize: 20px
    fontWeight: '700'
    lineHeight: 26px
    letterSpacing: -0.01em
  title-md:
    fontFamily: Inter
    fontSize: 15px
    fontWeight: '600'
    lineHeight: 20px
    letterSpacing: '0'
  body-base:
    fontFamily: Inter
    fontSize: 13.5px
    fontWeight: '400'
    lineHeight: 19px
    letterSpacing: '0'
  body-bold:
    fontFamily: Inter
    fontSize: 13.5px
    fontWeight: '600'
    lineHeight: 19px
    letterSpacing: '0'
  label-mono:
    fontFamily: JetBrains Mono
    fontSize: 12px
    fontWeight: '600'
    lineHeight: 16px
    letterSpacing: 0.02em
  stat-lg:
    fontFamily: JetBrains Mono
    fontSize: 24px
    fontWeight: '700'
    lineHeight: 28px
    letterSpacing: -0.02em
rounded:
  sm: 4px
  DEFAULT: 6px
  md: 8px
  lg: 10px
  xl: 14px
  full: 9999px
spacing:
  unit: 4px
  xs: 4px
  sm: 8px
  md: 12px
  lg: 14px
  xl: 20px
  gutter: 10px
  margin-mobile: 14px
---

# Design System: OCI-Pool Classic Dark (iOS)

## 1. Visual Theme & Atmosphere

OCI-Pool Classic Dark is a precision, telemetry-first dark iOS operations console crafted for cloud engineers who monitor multi-tenant Oracle Cloud infrastructure around the clock. Built on deep cool slate-obsidian surfaces with sharp hairline borders and vibrant emerald accents, it conveys speed, technical authority, and zero-distraction nocturnal clarity.

Unlike the warm editorial Claude theme, Classic Dark leans into crisp structural geometry, tighter corner radii, higher-contrast color-coded module iconography (emerald, cyan, amber, violet, and cobalt), and vivid live status indicators such as pulsing orange/emerald telemetry dots. Paired with native iOS tab navigation, swipeable lists, and dark translucent sheets, it delivers dense operational control right from an iPhone.

## 2. Color Palette & Roles

### Primary Foundation
- **Obsidian Slate Canvas (`#060a0d`)**: Deep cool-black primary iOS background and terminal surface.
- **Carbon Panel Surface (`#0d1216`)**: Primary cards, grouped list containers, top navigation bar, and bottom tab bar base.
- **Elevated Graphite (`#151c21`)**: Secondary nested surfaces, hover/pressed rows, search bars, and input backgrounds.
- **Steel Track (`#1e252a`)**: Progress bar tracks, metric gauge backgrounds, and segmented control containers.
- **Cool Hairline Border (`#232a2f`)**: Crisp `1px` panel outlines; brighter steel edge (`#323c44`) for focused inputs and active card accents.

### Accent & Interactive
- **Vitality Emerald (`#35c177`)**: Primary CTA buttons, active tab bar selection, active left-edge indicators, and healthy system highlights.
- **Deep Emerald Text on Accent (`#040c06`)**: High-contrast dark ink placed directly atop solid Vitality Emerald buttons for optimal WCAG legibility.
- **Emerald Glow Container (`#003b15`)**: Tinted badge fills, active filter chips, and subtle selection highlights.

### Typography & Text Hierarchy
- **Crisp Ice White (`#f6f9fb`)**: Primary headings, KPI counters, instance names, and emphasized data.
- **Silver Mist (`#ccd2d6`)**: Body text, standard list labels, and secondary card content.
- **Cool Slate Gray (`#8d9398`)**: Metadata, region codes, timestamps, and subtitles.
- **Dim Steel (`#5d646a`)**: Placeholders, inactive tab labels, and subtle separators.

### Functional States & Module Coding
- **Vitality Emerald (`#35c177`)** / container `#003b15`: Running instances, engine active, successful grabs.
- **Ocean Cyan (`#00b6be`)** / container `#003a3f`: Proxy pool, network probes, IPv4/IPv6 elasticity.
- **Amber Signal (`#ef852e`)** / container `#511a00`: Active pulse indicator dot, quota warnings, capacity backoff retries, system module icon tint.
- **Crimson Alert (`#f05653`)** / container `#590a0e`: Critical errors, bad IP alerts, failed attempts, destructive termination actions.
- **Electric Cobalt (`#6898e8`)** / container `#0b2b5f`: Info states, speed tests, and developer tools.
- **Neon Violet (`#8b7bd8`)** / container `#3a1c55`: Resource/VPS module badges, API environment tags, and AI assistant highlights.

## 3. Typography Rules

### Hierarchy & Weights
- **Primary Sans (`Inter` / iOS SF Pro & PingFang SC)**: Crisp geometric sans-serif with bolder display weights (`700`) for rapid glanceability in dark environments.
  - Large iOS Navigation Title: `28px` Bold (`700`), tracking `-0.02em`.
  - Section / Sheet Headline: `18px–20px` Bold (`700`).
  - Card Title / Row Primary: `15px` Semibold (`600`).
  - Body Copy: `13.5px` Regular (`400`), line-height `1.4`.
- **Technical Monospace (`JetBrains Mono`)**: Heavy usage across all numerical telemetry, IP addresses, OCIDs, retry counters, latency charts, and streaming boot logs with strict `tabular-nums`.

### Spacing Principles
- Tighter, disciplined operational density (`14px` horizontal margins, `10px` card gutters, `12px–14px` internal card padding) to maximize visible status rows while preserving comfortable `44pt+` iOS tap targets.

## 4. Component Stylings

### Buttons
- **Primary CTA**: Solid Vitality Emerald (`#35c177`) fill with Deep Emerald Black (`#040c06`) bold text, crisp `6px–8px` corner radius, `46px–48px` height.
- **Secondary Button**: Elevated Graphite (`#151c21`) fill with `1px` Cool Hairline Border (`#232a2f`) and Crisp Ice White (`#f6f9fb`) text.
- **Danger Button**: Deep Crimson Container (`#590a0e`) fill with `1px` Crimson border (`#f05653`) and bright coral-red text.

### Cards & Containers
- Carbon Panel (`#0d1216`) cards on Obsidian Slate (`#060a0d`) canvas with crisp `1px` borders (`#232a2f`), compact `8px–10px` corner radius, and deep subtle shadows (`0 6px 20px rgba(0,0,0,0.4)`).
- Selected or active operational cards feature a sharp `3px` Vitality Emerald left accent bar or subtle glowing status dot.

### Navigation
- **Top Bar**: Dark translucent Carbon Panel header (`#0d1216` with blur) featuring a bordered live "Engine Running" pill (pulsing emerald dot + mono status), clock/sync indicator, and crisp white utility icons.
- **Bottom Tab Bar**: 5-tab dark frosted iOS tab bar (`#0d1216` at 92% opacity with `1px` top border `#232a2f`). Active tab lights up in Vitality Emerald (`#35c177`) with a tiny top indicator pill or amber pulse accent; module sections in "More" retain distinctive color-coded icon badges (emerald, cyan, violet, amber, cobalt).

### Inputs & Forms
- Elevated Graphite (`#151c21`) fields with `1px` Cool Hairline Border (`#232a2f`), `6px–8px` radius, high-contrast Ice White values, and glowing Vitality Emerald focus outline.
- Scenario time-window pills and shape toggles use dark bordered chips that switch to Emerald Glow (`#003b15`) with `#35c177` border and text when active.

### Domain-Specific Components
- **Telemetry Gauges & Sparklines**: High-contrast emerald (`#35c177`) and cyan (`#00b6be`) line/area charts over Steel Track (`#1e252a`) grids.
- **Status Pills**: Compact tinted badges with vivid borders and monospace status labels (`RUNNING`, `BACKOFF 12s`, `ARM 1:6 OK`).
- **Live Terminal Stream**: Deep `#060a0d` inset console card with syntax-highlighted `INFO` (emerald), `WARN` (amber), and `ERROR` (crimson) monospace log rows.

## 5. Layout Principles

### Grid & Structure
- Target flagship baseline: **iPhone 13 Pro Max (`428 × 926pt`, @3x `1284 × 2778px`)** with standard iOS Notch status bar safe area (`47pt` top inset — never Dynamic Island) and `34pt` bottom Home Indicator safe area.
- 2-column high-contrast KPI tiles (`10px` gutter) paired with full-width telemetry panels and scannable operational card lists, leveraging the `428pt` width for clean single-line cloud specs and IPv4/region badges.
- Horizontal `14px` page margins for slightly higher data density.

### Whitespace Strategy
- Compact `4px` base grid (`8px` inner gap, `10px` grid gutter, `14px` card padding, `16px–20px` section spacing), maintaining >= `44pt` touch targets on all buttons and list actions.

### Alignment & Visual Balance
- Strict left-aligned labels and status indicators balanced by right-aligned tabular monospace metrics, latency badges, and action chevrons.

## 6. Design System Notes for Stitch Generation

### Language to Use
- Precision dark-mode iOS cloud telemetry console, deep cool slate-obsidian canvas, carbon panel cards with crisp hairline borders, vibrant emerald primary accents, color-coded functional module badges, tabular monospace cloud metrics, native iOS tab bar and compact high-clarity cards.

### Color References
- Obsidian Slate canvas `#060a0d`, Carbon Panel cards `#0d1216`, Elevated Graphite `#151c21`, Cool Hairline Border `#232a2f`, Ice White text `#f6f9fb`, Vitality Emerald `#35c177`, Ocean Cyan `#00b6be`, Amber Signal `#ef852e`, Crimson Alert `#f05653`.
