---
name: StrongPassword
description: Three-pane account browsing and password generation for macOS.
colors:
  paper: "#FFFFFF"
  paper-dark: "#1E2024"
  alternate: "#FAFBFC"
  alternate-dark: "#24262A"
  sidebar: "#EDF1F6"
  sidebar-dark: "#292E35"
  navigation: "#D7E2EF"
  navigation-dark: "#374659"
  ink: "#1B2738"
  ink-dark: "#F1F4F9"
  secondary: "#536377"
  secondary-dark: "#B1BCCD"
  sidebarLabel: "#546376"
  sidebarLabel-dark: "#BDC7D4"
  accent: "#0963C6"
  accent-dark: "#79B9FF"
  digit: "#1957BB"
  digit-dark: "#88BEFF"
  symbol: "#99452B"
  symbol-dark: "#F7AF90"
typography:
  title: { fontFamily: system-ui, fontSize: "22pt", fontWeight: 600 }
  title2: { fontFamily: system-ui, fontSize: "17pt", fontWeight: 600 }
  paneTitle: { fontFamily: system-ui, fontSize: "15pt", fontWeight: 600 }
  title3: { fontFamily: system-ui, fontSize: "15pt" }
  password: { fontFamily: ui-monospace, fontSize: "15pt" }
  rowTitle: { fontFamily: system-ui, fontSize: "13pt", fontWeight: 600 }
  body: { fontFamily: system-ui, fontSize: "13pt" }
  callout: { fontFamily: system-ui, fontSize: "12pt" }
rounded:
  field: "6pt"
  destination: "7pt"
  search: "8pt"
  identity: "13pt"
spacing:
  labelGap: "4pt"
  actionGap: "8pt"
  controlGap: "12pt"
  fieldInset: "16pt"
  contentInset: "20pt"
  editorInset: "24pt"
  inspectorInset: "28pt"
components:
  destination-selected: { backgroundColor: "{colors.navigation}", textColor: "{colors.ink}", rounded: "{rounded.destination}", height: "32pt", typography: "{typography.rowTitle}" }
  search: { rounded: "{rounded.search}", height: "32pt", typography: "{typography.body}" }
  account-row: { typography: "{typography.rowTitle}", padding: "1pt 9pt" }
  toolbar-icon: { size: "28pt" }
  password-field: { typography: "{typography.password}", padding: "16pt 0" }
  generated-result: { typography: "{typography.password}", padding: "12pt 0" }
---
# Design System: StrongPassword

## Overview

**Creative North Star: "三栏浏览"**

Start in 账户管理. The sidebar sets the scope, the list distinguishes similar names by their parent paths, and the inspector keeps each copy action beside its value.

密码生成 keeps the same sidebar and replaces the list and inspector with one wide results pane. Both views use the Mac’s current appearance, system typography and familiar keyboard controls.

**Key Characteristics:**

- Persistent selection across resizable panes.
- Two-line account rows and selectable, wrapping detail values.
- Separate actions for copying a path, revealing a password and copying a password.

## Colors

Use the adaptive sRGB pairs in `AppTheme`. Each `-dark` value is the corresponding Dark Aqua color.

- **Surfaces** progress from cool `sidebar` through `alternate` in the list to `paper` in the inspector and results. Selected sidebar rows use `navigation`.
- **Text** uses `ink` for names and values, `secondary` for context and `sidebarLabel` for counts and groups.
- **Actions** use `accent` for the key symbol and copy confirmation. Native buttons, focus rings and list selection follow the system accent. Errors use system red with explanatory text.
- **Generated characters** use `ink` for letters, `digit` for numbers and `symbol` for punctuation. Repeat the colors in the footer legend.

## Typography

Use [Apple’s macOS text styles](https://developer.apple.com/design/human-interface-guidelines/typography) with system language fallback and default leading. The point sizes above document the defaults. Apply SwiftUI styles in code.

| Style | Use |
| --- | --- |
| Title / Title 2 | Selected account name / app and editor headings |
| Title 3 | Semibold pane titles, regular field values, monospaced passwords |
| Body | Labels and controls, semibold account names and active destination |
| Callout | Parent paths in lists, field labels, shortcuts and status |

Use tabular digits for counts and strength. Let generated strings wrap with 3 pt extra line spacing.

## Layout

Follow [Apple’s split view guidance](https://developer.apple.com/design/human-interface-guidelines/split-views) for draggable dividers and persistent selection. These dimensions and gaps are StrongPassword choices, in points.

- The workspace starts at a minimum of 880 × 660. Sidebar widths are 192 / 208 / 268 and list widths are 252 / 268 / 352 (minimum / ideal / maximum). The inspector takes the remaining width, at least 380, with content capped at 820.
- Align toolbars at 56 high. Inset results by 20 and inspector content by 28. Use 32 for destinations, 28 for directory rows and a minimum of 52 for account and result rows.
- Leave 4 between label and value, 8 between field actions and 16 above and below a detail field. The editor uses a 12-point grid gap inside a 24-point inset.

[Apple’s accessibility guidance](https://developer.apple.com/design/human-interface-guidelines/accessibility) gives macOS controls a default target of 28 × 28 pt and a minimum of 20 × 20 pt. The shared toolbar icon places a 14 pt SF Symbol inside the default target.

## Elevation & Depth

Adjacent panes use flat fills and native dividers. A 1 pt rule at 11% primary opacity separates generated rows. Sheets and alerts use system elevation.

## Shapes

Keep pane edges square. Use the field radius for directory highlights and multiline inputs. Search has an inset 2 pt accent stroke when focused. The inspector key sits on a 52 pt square with the identity radius.

## Components

- **Website icons.** Reserve 24 pt beside the website input, 28 pt in each list row and 52 pt in the inspector. Keep the image aspect ratio on a neutral surface. Use a muted key in the list and the accent key in the inspector until a website icon is available.
- **Search and selection.** ⌘F searches across folders. Return moves focus to the list. Escape clears the query. The second line shows a parent path for gopass or a username for Keychain.
- **Inspector.** Keep 复制路径 (⇧⌘C) neutral and 复制密码 (⌥⌘C) prominent. Copying leaves a hidden value masked. Changing records clears revealed details. Show the copied field’s name for two seconds.
- **Generator.** Estimate strength from current settings in the toolbar. Keep the last generated count and length in the footer. Show a change reminder until regeneration and disable 重新生成 for invalid settings.
- **Editor.** Expand from 512 to 592 pt wide for multiline gopass passwords. Grow the same focused input from 28 to 124 pt high and move its actions below it. Disable saving while busy or invalid.

## Do's and Don'ts

### Do:

- **Do** give icon actions accessible Chinese names and retain native keyboard focus.
- **Do** preserve both ends of long paths with middle truncation in the list and wrap the full value in the inspector.

### Don't:

- **Don't** require a password reveal to copy a gopass path.
- **Don't** use real account data in previews.
