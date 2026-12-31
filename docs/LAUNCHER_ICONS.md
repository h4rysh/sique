# Android Launcher Icons & Adaptive Icon Specification

## Overview

Sique ships the unified **Eclipse Wedge** brand mark across Android adaptive icons (`mipmap-anydpi-v26`), Android 13+ themed icons (`<monochrome>`), legacy `mipmap-*` PNGs, Android 12+ splash screen, Flutter `SiqueLogoMark`, and web/PWA icons.

## Asset Inventory

| File Path | Type | Role | Dimensions | Colors |
|---|---|---|---|---|
| `android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml` | Adaptive Icon Resource | Root definition | N/A | References layers |
| `android/app/src/main/res/mipmap-anydpi-v26/ic_launcher_round.xml` | Adaptive Icon Resource | Circular launchers | N/A | References layers |
| `android/app/src/main/res/drawable/ic_launcher_foreground.xml` | Vector Drawable | Light mode foreground | 108dp × 108dp | `#111113` crescent + `#C4163C` core |
| `android/app/src/main/res/drawable-night/ic_launcher_foreground.xml` | Vector Drawable | Dark mode foreground | 108dp × 108dp | `#F5F5F7` crescent + `#FF375F` core |
| `android/app/src/main/res/drawable/ic_launcher_monochrome.xml` | Vector Drawable | Android 13+ Themed Icons | 108dp × 108dp | `#FFFFFF` (system tinted) |
| `android/app/src/main/res/values/colors.xml` | Color Resource | Light `ic_launcher_background` | N/A | Crisp Ceramic `#F4F5F7` |
| `android/app/src/main/res/values-night/colors.xml` | Color Resource | Dark `ic_launcher_background` | N/A | Matte Obsidian `#0B0B0E` |
| `android/app/src/main/res/mipmap-*/ic_launcher.png` | PNG | Legacy launcher icons | 48–192px | Obsidian `#0B0B0E` + `#F5F5F7` + `#FF375F` |
| `web/favicon.png`, `web/icons/Icon-*.png` | PNG | Web & PWA icons | 32–512px | Obsidian `#0B0B0E` + `#F5F5F7` + `#FF375F` |
| `lib/presentation/widgets/sique_logo_mark.dart` | Flutter `CustomPainter` | In-app mark & wordmark | Scalable | Theme-reactive (`sc.textPrimary` + `sc.accent`) |

## Adaptive Icon Safe Zone Compliance

- **Total Viewport**: 108dp × 108dp.
- **Safe Zone**: Centered circle of diameter 66dp (radius 33dp centered at `(54, 54)`).
- **Eclipse Wedge Geometry**:
  - Primary sculpted disc: center `(54, 54)`, radius `27dp` (strictly inside the `33dp` safe zone).
  - Asymmetric negative-space cutout: center `(67, 41)`, radius `14.5dp`.
  - Floating Sique Crimson equilibrium core: center `(67, 41)`, radius `7.5dp`.
  - Single-path vector crescent (`M80.12,47.17 A27,27 0 1,1 60.83,27.88 A14.5,14.5 0 0,0 80.12,47.17 Z`) with zero raster masks.
