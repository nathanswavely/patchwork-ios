---
name: Patchwork for iOS
description: Clean native browsing for independently operated community quilts.
colors:
  accent-light: "#C43D07"
  accent-dark: "#E8734A"
  ground-light: "#F4F0E8"
  ground-dark: "#151820"
  surface-light: "#FAF6EE"
  surface-dark: "#1C2028"
  border-light: "#DDD8CC"
  border-dark: "#2A2E38"
  text-light: "#2A2520"
  text-dark: "#E0DBD4"
  text-muted-light: "#57514A"
  text-muted-dark: "#ADA79E"
typography:
  display:
    fontFamily: "Shantell Sans, SF Pro Display, -apple-system, sans-serif"
  headline:
    fontFamily: "Space Grotesk, SF Pro Text, -apple-system, sans-serif"
  body:
    fontFamily: "Space Grotesk, SF Pro Text, -apple-system, sans-serif"
  label:
    fontFamily: "Space Grotesk, SF Pro Text, -apple-system, sans-serif"
rounded:
  tile: "8pt"
  card: "6pt"
spacing:
  sm: "8pt"
  card: "14pt"
components:
  primary-action:
    backgroundColor: "{colors.accent-light}"
    textColor: "#FFFFFF"
  filter-control:
    backgroundColor: "{colors.surface-light}"
    textColor: "{colors.text-light}"
  patch-card:
    backgroundColor: "{colors.surface-light}"
    borderColor: "{colors.border-light}"
    textColor: "{colors.text-light}"
    rounded: "{rounded.card}"
    padding: "10pt 12pt"
    coverHeight: "100pt"
  patch-tile:
    backgroundColor: "{colors.surface-light}"
    textColor: "{colors.text-light}"
    rounded: "{rounded.tile}"
    padding: "{spacing.sm}"
---

# Design System: Patchwork for iOS

## Overview

**Creative North Star: "The Quiet Public Map"**

Patchwork is a direct, native iOS reader for independently operated communities. It keeps the web quilt's spatial behavior and vocabulary while using system typography, semantic surfaces, SF Symbols, and familiar navigation. The quilt itself is the patches' own: each tile is drawn from the palette, block, rotation and motif its admins chose (or the hash assigned), cut on the web's own lattice with a small gap between tiles, weave and seam ink on the fabric, and corner marks on it, as the web draws it by default. The chrome around the quilt stays system; the app adds no hand lettering or generated raster decoration of its own, and like the web's default it leaves out the bevel, the raking light and the folds.

The quilt, map, and list are one discovery instrument. Filtering repacks the matching patches, the list follows quilt placement by default, and a selected patch opens its profile without losing the active filter or viewport. The AccentColor asset supplies the light and dark tint for actions and selection.

**Key Characteristics:**

- Native `TabView`, `NavigationStack`, sheets, lists, and SF Symbols.
- SF Pro and Dynamic Type for all reading content and controls.
- Semantic system colors and materials in light and dark appearances.
- UIKit-backed quilt canvas with direct pinch and pan gestures.
- Vector tiles from the shared palette and block registries; seam ink, corner marks and name badges that hold their size on screen at any zoom.

## Colors

The app is native but not anonymous. Its six colours are the site's, not iOS's defaults: the quilt is the patches' own (see Fabric), and this is the room it hangs in. Five neutrals plus one tint, all asset-backed in `Assets.xcassets/Palette` with light, dark and Increase Contrast variants, and reached only through the `Color` extension in `Palette.swift` — never as a literal at a call site.

### Primary

- **AccentColor light** (`{colors.accent-light}`) and **AccentColor dark** (`{colors.accent-dark}`): the web's `--color-accent`, a rust that belongs to the same fabric wall as the tiles (Rust `#A0430A`, Safety Orange `#E3480B`). It replaced the site's primary blue, because a blue tint on a white-ish list is indistinguishable from stock iOS however carefully it is chosen. Read it as `Color.pwAccent`, which names the asset: `Color.accentColor` answers with whatever tint the environment is carrying, and until something sets it that is the system's own blue — the app was drawing iOS blue for exactly that reason.

- **pwOnAccent**: the word on an accent fill — white on the light rust, black on the dark one, where white measures 3:1. **pwDestructive** is the red for what cannot be taken back (deleting, declining, leaving): a deeper red than the system's in light mode, where the system's is 3.4:1 as words and 3.6:1 under white, and the system's own in dark. Chips (a role, a notice's state, an outcome, a vote) keep their colour in the fill and set the word in ink, through `chipFace()`.

**The tint is for controls, not for words.** It marks a selected segment, a toggle, a prominent button, the follow heart, a chip standing for a live state. Interactive *text* is ink in all three of its forms: a link reads as `pwText` with a small exit arrow (`View.exitLink()`), a text door within the app reads as ink with the platform's chevron (`View.inkRow()`), an act that is neither — "Try again", "Load more", "Show all tags", "Show the rest of the quilt" — reads as ink with its own leading glyph (`View.inkAction(_:)`), and a link inside prose is underlined rather than coloured. `exitLink` and `inkRow` take `fills: false` where the word shares its line with something else. Colouring every tappable phrase is what made the app read as a web page in iOS clothing, and a page full of coloured phrases stops saying anything at all.

### Neutral

Each is lifted from a web token, so a reader who knows the site recognises the app.

| token | light | dark | from |
| --- | --- | --- | --- |
| `Color.pwGround` | `{colors.ground-light}` | `{colors.ground-dark}` | `--lt-canvas` raw cotton / raw denim, which is also `--color-bg` |
| `Color.pwSurface` | `{colors.surface-light}` | `{colors.surface-dark}` | `--color-surface`, one step off the ground |
| `Color.pwBorder` | `{colors.border-light}` | `{colors.border-dark}` | `--color-border`, the unbleached-thread family `QuiltInk.thread` draws from |
| `Color.pwText` | `{colors.text-light}` | `{colors.text-dark}` | `--color-text` |
| `Color.pwTextMuted` | `{colors.text-muted-light}` | `{colors.text-muted-dark}` | `--color-text-muted` |

The ground reaches the quilt canvas, List, Events, Discover, the quilt picker, the info stack and the docked profile; the surface is what a card, a row and the profile's head are made of. Increase Contrast moves each further from the ground (light `#F7F4ED` / `#FFFFFF` / `#A9A294` / `#1A1510` / `#4E483F`; dark `#0E1016` / `#242A33` / `#4A5060` / `#F5F2EC` / `#BAB4AA`), which is the asset catalog's job rather than a branch in code.

Contrast (WCAG, against the ground): text 13.4:1 light and 12.9:1 dark; muted 6.9:1 light and 7.4:1 dark (they were `#6B655C` and `#9B958C`, 5.1:1 and 6.0:1, until the accessibility audit found the text face's thin strokes reading lighter than their colour); accent as text on the surface 4.8:1 light and 7.0:1 dark — AA for body text at both ends. The hairline is decorative and is not asked to carry meaning.

System materials stay system: the top bar's glass controls, the corner view switcher, sheets and the tab bar are the platform's, and semantic colours stay wherever a system component owns them (`.separator` on a system list's own rules, `.red` on an error, the system's own selection).

**The One Tint Rule.** One tint communicates interaction. Meaning must remain available through text, shape, position, and VoiceOver state. The five neutrals are not tints: none of them may stand for a state.

### Display settings

Two standing choices belong to the reader, not to the quilt, and neither needs an account (docs/adr/112). They live in a **Display** sheet on the account menu and are held in `UserDefaults` on the device: nothing about them is sent anywhere, so the preference never becomes user data.

- **Theme** — System, Light, or Dark, applied as `preferredColorScheme` at the app's root. System is the default and follows the device.
- **Colors** — Default or Muted. Default is the default on every quilt and no quilt setting moves it: loud is the intent and muted is the accommodation.

**Muted.** Muted never adds a colour a patch didn't choose; it takes away what it has to and keeps the rest. A tile's identity colour carries its hue through untouched, its lightness is *set* to a step on a ramp every tile in the quilt shares (`0.64, 0.86, 0.28, 0.50, 0.75, 0.38` in OKLCH L, indexed by bundle slot), and its chroma is only ever capped at `0.09`, never raised. Capping rather than setting is what keeps that sentence true, and it dissolves the achromatic case instead of answering it: Stage Black has no chroma to cap, so a patch that chose to be achromatic stays a grey ramp. Normalising lightness is the part that does the work — the quilt shouts in chroma and in value contrast, and value contrast is the one that carries across a room. The slot *count* is preserved rather than filled out to six, because muted may take colour away and may not add structure. Out-of-gamut results lose chroma by binary search, never hue. Muted reaches every colour that stands for something — tiles, ghost fills, motif discs, and any identity colour a surface reads — and the quilt recuts in place when it changes.

### Fabric

The quilt's colours are the patches', never the app's. A tile draws from its **bundle** (up to six fabrics off the curated fabric wall), else its pinned **palette** (eight album palettes and eighteen wall cuts, in the web's registry order), else the palette the web's `hashStr` assigns from the patch id — bit for bit the same hash, so a patch wears the same tile here as on the site. Slot one is the **identity colour**, the one colour that stands for the patch anywhere it is not a full tile (its motif disc). Ink on a fabric is `#151820` or white by WCAG luminance, threshold 0.18, as the web decides it.

Ink around the fabric follows the web's textile tokens and flips with the theme: seam ink `rgba(28,24,18,0.55)` light / `rgba(0,0,0,0.72)` dark; thread `#c8c0b0` / `#2e3240` (badge border); heavy thread `#7a746a` / `#4a5060` (mark rings); badge fill `rgba(250,246,238,0.45)` / `rgba(0,0,0,0.5)` with text `#2a2520` / `#e8e6e3`. Status discs are `rgba(0,0,0,0.55)` in both themes, so a tile's own colour never means "unclaimed". The canvas ground is `pwGround` — the textile canvas the ink was taken from, not iOS grouped grey.

## Typography

The site's two typefaces, bundled and registered (`Patchwork/Fonts`, `UIAppFonts` in `Patchwork/Info.plist`), reached only through `Font.pw.*` / `PWType` (`Typography.swift`).

**Body/UI Font:** **Space Grotesk** (variable, `wght` 300–700; PostScript `SpaceGrotesk-Light`) — everything a person reads or operates.
**Display Font:** **Shantell Sans** (variable, `wght` 300–800; PostScript `ShantellSans-Light`) — the hand-lettered voice, and only where a screen or a patch says its own name: the large navigation titles, "Patches", the quilt's name in the picker and the info stack, the patch name in the profile's head.
**Mono:** a monospaced system variant, only for technical origins (an atproto handle).

Both are SIL Open Font Licence 1.1; the texts are in `docs/third-party/`. Both are shipped as their single variable TTF, so a weight is a coordinate on the `wght` axis rather than another file, applied through `kCTFontVariationAttribute` and clamped to the axis range — an out-of-range coordinate silently returns the font's default instance, which is Light for both. Every size is the system's own for its text style at the Large content size and is then scaled by `UIFontMetrics`, so Dynamic Type reaches the bundled faces exactly as it reaches SF Pro, up to the accessibility sizes. If a face fails to register, every call falls back to SF Pro at the same style and weight: the app is legible with no bundled fonts at all.

The UIKit chrome SwiftUI does not reach — navigation bar titles, tab bar labels, the quilt's name badges — is set once through `PWType.install()` and `PWType.baseFont`.

Use `Font.pw.largeTitle`, `.title2`, `.headline`, `.body`, `.subheadline`, `.caption` and their semibold variants; Dynamic Type and the operating system still control their metrics.

### Hierarchy

- **Display** (Shantell Sans, 700): a screen or a patch naming itself — the large navigation titles, "Patches", the quilt's name, the profile head's patch name.
- **Headline** (Space Grotesk 600): patch and event names in a list.
- **Title** (Space Grotesk 700): sheet introductions and section titles that are not a name.
- **Body** (regular, Body system style): descriptions and explanatory copy.
- **Label** (medium, Caption or Footnote system style): dates, hosts, filters, and metadata.

**The Scaling Rule.** Reading views grow with Dynamic Type. Spatial tile labels use intentional tail truncation; the full name remains available to VoiceOver, in List, and in the profile.

## Layout

Controls stay inside safe areas; the canvas itself runs under the status bar, the top bar and the tab bar, the way Apple Maps does, and the top bar paints nothing over it — each control carries its own glass. Top-level browsing is a three-item `TabView` — Quilt, Events, Discover — with a `NavigationStack` in each tab, plus a fourth, Dashboard, that arrives with an account and leaves with it. The Quilt tab's item wears the quilt's own icon (read from `instance/icon` and rasterised when it is SVG), and holding it opens the switcher card, the way a profile tab switches accounts; the account menu's Switch quilt opens the same card for anyone who cannot hold. The card is a sheet at the medium detent with a drag indicator, on the ground, in card rows: **This quilt** — the whole quilt under the instance's name and **My Quilt**, a checkmark on the lens in use, and for a signed-out reader one muted line in place of My Quilt rather than a stub; **Other quilts** — every saved quilt but this one, which connect on a tap because they were confirmed when first saved (the section is absent when there are none); and **Find a quilt**, which closes the card and opens the full picker with its own search, Done, and inspect-and-confirm. The tab's label says which lens is on: "Quilt", or "My Quilt". A badged bell sits beside the account menu wherever there is an account, and opens the notifications sheet.

One top bar sits on every discovery surface: **Filter** leading (badged with the active count; present only where the surface narrows), the **search field** in the centre — the same untinted Liquid Glass the bar's buttons wear (a thick material with a hairline where the system has no glass) and the field itself, not a door to one — and the **account** menu trailing (Sign in, or the person's name, Notifications with its unread count, Settings, and Sign out; About this quilt; Display; Switch quilt), which gives way to an X while the field is live. The unread count rides the account glyph as a badge. The tab bar's Search tab is a place: choosing it keeps the pill selected and the field live, and the X returns to the tab the reader came from. Detail screens use inline navigation titles and preserve the edge-swipe back gesture.

The Quilt/Map/List switch is a native segmented control floating over the foot of the canvas above the tab bar, in thumb reach. There is no fit or recentre control; the initial fit and pinch are enough. Quilt uses `QuiltCanvas`, a UIKit `UIScrollView` with zoom and pan; its gesture zoom runs 0.3–6, and on a viewport 700pt wide or narrower the initial fit is floored so a 1×1 tile is at least 60pt (the badge threshold plus 8) and capped at 2.4 — a quilt fitted whole into a phone is anonymous confetti, so it starts legible and lets the person pan. Filtering matches selected interests with OR semantics and intersects them with the search chip, case and diacritic insensitively over name and description. Matching patches repack from their original sizes, while clearing filters restores the baseline arrangement. Map uses actual coordinates and the same narrowed collection; List is a stack of patch cards, ordered by Quilt order, Recently added, or A→Z — the web's own three names — and states the count in its header.

Scope is the third lens, beside the filter and the search chip (web ADR 022, 035). The whole quilt is the default for everyone and every launch starts there; nothing persists the choice. My Quilt is offered only to a signed-in reader and is the server's narrowing, not the client's: `nodes/tree?scope=my` and `events?scope=my` answer with the patches the reader holds an active membership on, and the events those patches host or are a confirmed link on. It narrows the quilt, the map, the list and the Events tab; Discover and the search field's results read the whole quilt, and the Dashboard is the account's own. Switching scope keeps the filter and the chip. Signing out returns to the whole quilt. The empty states name the lens: "Nothing in My Quilt yet" with Show the whole quilt and a door to Discover; "No patches match your filter in My Quilt" with Clear filter and Show the whole quilt; and on Events, "No events in My Quilt" and "No events match your filter in My Quilt" with the same exits.

At initial fit on a phone, the smallest tile is at least 60pt wide. Manual zooming out can make tiles smaller; List provides conventional full-size targets. Names are not painted on tiles: they float as name badges that appear as tiles earn room (see Quilt Tiles). The full patch name is the tile's accessibility label and the tap opens its profile.

The canvas fills the available iPhone or iPad viewport. Profiles dock as native sheets on both device classes; a persistent side-by-side profile is not implemented.

## Elevation & Depth

Depth is stated by surface and hairline, with the one soft shadow the web itself carries. A card is `pwSurface` on `pwGround`, cut out with a 1pt `pwBorder` stroke at the site's 6pt radius and lifted by its `0 2px 10px var(--color-shadow)` — faint in light, all but absent in dark. That is the whole elevation system. There is no other custom shadow or glass beyond the quilt's own ink — the soft spot behind a corner mark and the seam stroke along a tile's edge are the quilt's, not the app's — and the system's materials are used unaltered where the system presents them. Where a grouped `List` remains, it is re-grounded rather than restyled: `scrollContentBackground(.hidden)` over `pwGround` with `pwSurface` rows (`View.groundedList()`). Reduce Motion disables animated repacking and uses the platform's reduced transition behavior.

**The Live Surface Rule.** Opening a profile keeps the quilt's filter and viewport alive behind it. Filtering never dismisses the profile; changing quilts does. One temporary overlay at a time: a tap on the canvas behind the filter sheet closes the sheet first, then docks the patch.

## Shapes

Use system-rounded controls and native sheet corners. Tiles are very nearly square and stand a small gap apart, with the ground showing through; each wears its own edge of seam ink. Corner marks are bare 16pt glyphs; badges are pills with a half-em radius. Cards are 6pt continuous-radius rectangles — the site's `--radius` — with a 1pt border, a 100pt cover strip and a 10 × 12pt body; a standalone tile miniature is an 8pt-radius square, the same corner the quilt's tiles wear. Prefer a re-grounded system list wherever the content is a setting or a document; a card is for a thing that could move to another surface — a patch, an event, a member. The web's wandering lattice and raw-edge wobble are not drawn yet — when they are, the seam still belongs to the boundary, not to either tile.

## Components

### Buttons

- **Rule:** the tint fills a control; it never colours a word (see Colors).
- **Shape:** native button styles with a 44pt minimum hit area.
- **Primary:** `.borderedProminent` for Find quilt and Explore quilt using `Color.accentColor`.
- **Secondary:** `.bordered`, `.plain`, or `Link` for Cancel, Done, website, directions, and sharing.
- **State:** use system pressed, focus, disabled, and VoiceOver states; never rely on hover.

### Forms

The app asks for almost nothing, and sign-in is the first thing it asks for at all (`SignIn.swift`). A bare `TextField` on the textile ground has no edge, so every field wears one modifier — `View.fieldStyle()` (`FieldStyle`, Palette.swift): `pwSurface`, a 1pt `pwBorder` hairline, a 10pt continuous radius (the card's materials at a smaller corner, because a field is a smaller thing than a card), 12pt padding and a 44pt minimum height. The tint stays out of it; a field is not an act.

- **A step** is a heading in the display face, one sentence in `pwTextMuted`, the field, the refusal, then one `.borderedProminent` button in the accent taking the full width. Anything secondary beside it is an `inkAction`, never a coloured word.
- **A refusal** sits under the field it is about, never at the foot of the step, and it is the server's own sentence wherever the server wrote one.
- **A rule the client can check** (the username) is a muted hint while it is being typed and a correction only once the person has left the field or pressed the button. Editing clears it.
- **The second way in.** The address step ends in one quiet `inkAction` — "Use a recovery code instead" — which opens a step of its own: a username, a code in a monospaced field (no capitals, no correction; the hyphens and case are the server's business, and the button waits for twelve characters once they are out), and "Use email instead" back. A wrong pair gets one sentence whatever was wrong, because the server deliberately gives one; the rate limit gets its own. It lands exactly where a code sign-in does.
- **A filled button's label is white** (`primary-action`): the app's root sets ink on every descendant, and a prominent button has to say so itself.
- **Placeholders** are `Text(verbatim:)`. A string literal shaped like an email address is parsed as Markdown and drawn as a blue link — in the field whose whole job is to hold one.

### Filters

- **Style:** the Filter button opens a sheet of chips — every tag the quilt wears, most-worn first, with the search chip among them — over the canvas, which repacks live behind it. Chips are plain: only Discover says how many patches wear a tag, and the number it says is the quilt's own (`tags` → `node_count`), so both surfaces rank by one thing. Inactive chips are grey; the one tint marks the active ones.
- **State:** the active count badges the Filter button; Clear removes search and interests together. Map, Quilt, and List read the same state.

### Badges and the bell

- **The idiom:** a count on a bar button is a small accent capsule, `minWidth` 16, the caption2 semibold numeral in the system background colour, hung on the glyph's top-trailing corner. Two controls wear it — the Filter button's active-filter count and the account glyph's unread count — and they are the same badge, because a count is a count wherever it sits. Past ninety-nine it says `99+`: three digits in a 16pt capsule is not a number anybody reads.
- **Room for it:** the Filter button offsets its badge out past its glyph, which works at the bar's leading edge. The account glyph at the trailing edge pads itself first, hangs the badge inside the padded frame, and puts the balance back with the opposite padding, so the capsule cannot clip it. The padding is unconditional: the glyph must not shift when the count arrives.
- **The bell is a row of the account menu**, not a second bar button: a second button squeezed the field, and what it opens is the account's. Signed out there is no row and no badge, and the count is zero rather than unknown.

### Notifications

- **Style:** a sheet, a `NavigationStack`, cards on the ground — not a stock list. Chips across the top in the web's order (All · Proposals · Governance · Membership · Events · Moderation) plus an Unread-only toggle, wrapping in the same `FlowLayout` the filter sheet uses rather than scrolling sideways, because the chip that gets pushed off the end is the one that is not a category.
- **A row:** the type's mark in muted ink at the leading edge (the web's `NotifIcon` table, in SF Symbols), the title, two lines of body, the relative time, and an unread dot in the accent — the one thing on the screen about to be acted on. The whole card is the door; Dismiss is a swipe and a row menu, never a second button inside the card.
- **Acts:** Mark all read and Clear all live in the bar's menu, and Clear all asks first and says out loud that it clears the quilt rather than the page. "Load more" is an ink act while there is a cursor.
- **Empty:** "Nothing here yet." with a muted line that names the filter it is empty under. "You're all caught up" is a lie to somebody who has narrowed the list.

### Settings

- **The drill-down:** the account menu's Settings (a gear, between Notifications and Sign out) opens a sheet holding a `NavigationStack` titled Settings: the person's name and handle on the quilt, then the sections as re-grounded rows — Profile, When you open Patchwork, Discovery, Security, Your data — each with a muted line saying what is inside or what is set, each pushing its own page. One level on screen at a time and one way back, which is the web's phone layout (web PR #363) and the platform's own.
- **Profile:** the username (it cannot change) with View public profile as an exit link, then display name, bio and links. A link row is its label and address with "Remove link" wrapped under it, never squeezed beside; "Add link" is an ink act. Save rides the bar so the decision is within reach however long the links run, and it is disabled until something differs: only the changed fields travel, and a link with no address is dropped.
- **The two switches** — Start on My Quilt, and Hide patches with amended linings — each on its own page, saved the moment they move, put back with a sentence if the quilt refuses. The first changes the next launch and says so; the second reloads the quilt.
- **Security:** recovery codes (how many remain, Generate — behind a confirmation once a set exists — and, the moment a set is made, the ten codes in a monospaced block with Copy and Share wrapped under it and the sentence that they replace any earlier set and are shown once); the signed-in devices, "This device" as a quiet outlined tag, a Sign out ink act under every other row (and a swipe), and Sign out other devices behind a confirmation; and one muted line about passkeys, which this build does not have and does not stub.
- **Your data:** the personal export and the member seamrip, each a sentence and one row; the file is named as the quilt names it and handed to the share sheet.
- **Delete account is last, alone, and red** — the one row that cannot be taken back, and on its own page rather than folded into another, so nobody reaches it by scrolling past something else. The page says what goes (name, address, bio, links, contact card, memberships, notifications, sessions, codes), what stays ("Deleted account" on the votes, proposals and posts, because a record that loses a voter is not a record), that the username is retired, and that none of it can be undone; then "Type your username to confirm", a destructive button armed only by an exact match, and a confirmation dialog before the call. A patch the person is the only admin of is listed as a door to that patch; a last instance admin gets the quilt's sentence. After it, the reader is on the quilt, signed out, with one plain alert.
- **The Confirm sheet** (`StepUp.swift`, reusable by anything the quilt gates on presence) reads what the session could confirm with and shows exactly one of three things: a recovery-code field when a code older than this sign-in exists; "sign out, then sign back in with one of them: you arrive confirmed" when every code is newer than the sign-in; and "you have none yet", with a door to making a set, when there are none. The four ways a code fails get four sentences, and a spend that leaves two or fewer says so before it continues. Passkeys are not mentioned on it.

### Search

- **Style:** the centre field activates in place; results list under it, on the ground, as patches (by name or description) and upcoming events (by title), each a way through to the thing itself. A found patch is a compact patch card, so the card a reader taps here and the card they tap in List are visibly one shape; an event takes the same surface with the platform's chevron, because that one is a push. "Show matches" is an ink act and the suggest row is an exit link. Cancel leaves the surface as it was.
- **Nothing found:** where the quilt says it takes suggestions (`submissions_enabled`), the empty result offers "Suggest “X” as a patch", which opens the native suggestion form with the typed name already in it (behind the sign-in sheet for a reader who is not signed in).
- **Rule:** typing never narrows the quilt. The last row — "Show matches on the quilt for …" — is the one act that sets the search chip.

### Patch Card

The one shape in the app that is not a system row. A card is "a bordered surface holding something that could move" (web CONTEXT.md), and a patch is exactly that, so List is a scrolling stack of cards on `pwGround` rather than a grouped list — which read as settings where the web reads as patches.

- **The card:** `pwSurface`, a 1pt `pwBorder` border, the site's own `--radius` of 6pt, and the site's soft `0 2px 10px var(--color-shadow)` — faint in light, all but gone in dark, where there is nothing for a shadow to fall on. Cards stack vertically with 12pt between them inside a 16pt gutter. The whole card is the door into the docked profile.
- **Cover strip** (`.card-image`): 100pt tall, full width, filled with the patch's own block — the same `QuiltBlocks.cuts` over `QuiltTheme.palette` the canvas draws, rotated about the centre and hairline-sealed, rendered square and cropped centre (`xMidYMid slice`). The unclaimed mark rides its top-left as the quilt's own 22pt dark disc with the white broken link; the follow chip takes the top-right, as it does on the web.
- **Body** (`.card-body`, 10pt × 12pt): the name at 15/700 with an 18pt **motif disc** inline before it — identity colour, ink or white glyph by luminance — then the counts at 12/600 in `pwText`, a `Moved` chip where the patch left, then up to two lines of the patch's own description in `pwTextMuted`. The card is one accessibility element: it already names the patch, so the drawing is decorative to VoiceOver.
- **Counts:** `N Members · N Events`, or `N Following · N Events` on a community listing, worded as the web's card words it. The event figure is every active event the patch owns — not the head's upcoming count, which answers a different question.
- **Follow:** a heart in a material chip on the strip's top-right, and it is a control wearing the state the server gave it. Signed out it opens the sign-in sheet; a stranger gets the outline heart; a follower the filled one, with a confirm behind it; a member or an admin their role's mark and no act, because leaving a patch is not something to do from a list; a pending request nothing. While the call is out the chip holds a spinner — the heart never fills before the quilt has answered — and it is withheld from a patch that has moved. It is one of the few places the tint belongs: a control, not a phrase.
- **`TileMiniature`** draws either fit — the square `.tile` with both corner marks, or the `.cover` strip — so anywhere else that names a patch gets the same drawing rather than a second decoration of it.
- **The compact card** (`CompactPatchCard`) is the same card for a *ranked* list — Discover's answer and the search results — where the cover strip is the wrong instrument: eight hundred-point covers turn an answer into a scroll, and in search they bury the row that narrows the quilt. The strip becomes the quilt's own 44pt square (`TileMiniature` at `.tile`, both marks) beside the body instead of above it; the motif disc, the counts wording and the `Moved` chip are unchanged, and each surface passes its own accessibility identifier. Only the cloth gets smaller. A card stack inside a `List` is `.listStyle(.grouped)` with `View.plainRow()` rows — a `.plain` list pins its section headers, and a header sliding over a card is the one thing this stack must not do.
- **Header:** "Patches", then `N results` — or `N of M` while the quilt is narrowed, so the filter's work is visible — and a `Menu` of the web's three orders: **Quilt order** (the placement the canvas is drawing, read back), **Recently added** (arrival, else listing, ties A to Z), **A→Z**.
- **Empty states:** a filter that empties the list says "No patches match your filter" with **Clear filter**, plus **Suggest a patch**, the native suggestion form, where `submissions_enabled`; an empty quilt says "No patches here yet" and offers only the suggestion. The list ends in the quiet footer strip.
- **Reuse:** `PatchCard` and `TileMiniature` live in `PatchCard.swift` so Discover rows and search results can adopt the same language.

### Quilt Tiles

- **Block:** one of the twelve curated blocks (Pinwheel, Ohio Star, Broken Dishes, Flying Geese, Four Patch, Nine Patch, Hourglass, Sawtooth Star, Rail Fence, Log Cabin, Bear's Paw, Windmill) or the patch's drafted block (a grid, seams between wall anchors, pieces coloured by bundle slot), rotated 0/90/180/270 about the tile centre. Every piece cut from one fabric is one shape layer, sealed with a hairline stroke of its own colour so no ground shows between two fabrics. A filler cell is a ghost block at 15% opacity, never named, never tappable. Unknown palette, block or motif keys degrade to the hash-assigned tile rather than erroring.
- **Cloth:** every tile is cut on one lattice whose grid points drift by a few hundredths of a cell, the web's own numbers (`QuiltCloth.swift`), so corners sit slightly off square and two neighbours read the same boundary. Edges run straight between corners. The weave (plain, twill or slub, one per fabric) lies over the fabric from a 36pt cell up, stronger on dark fabric than pale.
- **Gap:** tiles stand 5pt apart on screen and the ground shows through (web ADRs 2026-12-09, 2026-12-14). Past a 90pt cell the gap grows as the square root of the cell, to about 11pt at the closest zoom. It is cut from the lattice, never painted: a pinch only scales it, and once the quilt rests at a scale past the next power of two the fabric is cut again and cross-faded over 0.22s, or simply changes under Reduce Motion.
- **Edges:** each tile's own edge wears 0.6pt of seam ink with a pale highlight beside it, and from the opening zoom up a 1pt running stitch. All three are screen points, the same at any zoom. There is no binding. While a repack animates, the ink and the weave wait for the tiles to land; the stitch also stands down during a pinch.
- **Corner marks:** bare glyphs, no disc: the **motif** in white (top-left), and what the reader is to the patch (bottom-right), a gold star for a member or admin and a red heart for a follow. My Quilt draws no role mark. A glyph gets a soft dark spot behind it only where the fabric under that corner leaves it below 3:1. One size per tile — `min(22, tile × zoom × 0.3)` for the mark, its glyph 0.72 of that, inset 6pt — so a tile's marks appear and vanish together, and below 9pt they go. While a tile's name badge is up the badge carries the motif and the corner does not. The motif resolves chosen → first motif-bearing tag (from the quilt's `tags` vocabulary) → quilt mark.
- **Name badge:** the motif and the name in a frosted pill (caption size semibold, bounded at 17pt, 1.3 line height, 0.2em/0.4em padding, half-em radius, thread border; dashed and darker where the patch is unclaimed) pinned to the centre of its tile. A badge travels with the quilt: a pan moves the names exactly as it moves the cloth, so the screen's edges, the top bar, the tab bar and the corner view switcher cut a name where they cut its tile, and nothing on screen changes but its position. Only a zoom changes which tiles are named, live through the pinch, and the pill keeps its point size while the tile under it grows. The set depends on zoom and tile size alone, planned over the whole quilt, never on what is on screen. A tile earns a badge at 52pt on screen and an incumbent holds its badge down to 44pt; a new badge owes its neighbours 32pt of quilt and an incumbent 26pt on an 80pt tile, sliding toward the full gap near the floor. Incumbents are placed first, then larger tiles. A name sits flat until its neighbours leave no room, then stacks to two or three balanced lines (width cap 8.5em); only a name that fits at no depth gives up its badge. A name that comes or goes with a zoom fades over 0.18s, or simply appears and goes under Reduce Motion.
- **Interaction:** UIKit pinch/pan belongs to the canvas; tiles are native controls with full accessibility names and the hint “Opens patch details.” A tap on a badge opens that badge's patch, even where the pill overhangs a neighbour; the quilt still pans under it. Badges are not accessibility elements — the tile is.

### Quilt Info

The quilt's public account of itself, which the web spreads over /about, /label, /lining, /governance, /privacy and /terms and links from a footer strip on every page. Here it is one grouped list on the account menu's **About this quilt**, headed by the quilt's icon, name, host and its own description, then pushing to:

- **About** — the project's own orientation prose (What is this? / How does it work? / Where do patches come from? / What makes Patchwork different), the same on every quilt, with the quilt's description quoted as the quilt's own words rather than blended into it, and the Label's gist — who stewards this and roughly what it costs — as the handoff.
- **The Label** (`label`) — solo-first: one steward leads with the person, more lead with the roster. The stewards' prose, what this runs on with each service's purpose and why, the monthly total with the note that nobody audits it, a stale banner when the figures have not been reviewed since the date they were stated, the version and the two cross-quilt capabilities stated in both directions, support and feedback links, where it was seamripped from, and the door: where the exit is.
- **The Lining** (`instance/lining`) and the shipped **Governance** prose — the baseline every patch adopts, and how patches decide, in the project's own fixed words.
- **Privacy Policy** and **User Agreement** (`legal/{doc}`), dated only where the stewards replaced the shipped default.

Fetched documents are markdown, read as native blocks — headings, paragraphs, lists, quotes, rules — with each block's inline run parsed by `AttributedString(markdown:)` so links and emphasis work and everything grows with Dynamic Type. A notice and a reply are read with `hardBreaks`, where a single return is a line of its own, because they are typed into a box and the web renders them that way; a document keeps Markdown's own rule. Emphasis is set by the reader, not by `Text`: the bundled variable fonts have no bold or italic to hand over, so `Text` would substitute the system face at its own size. A strong run is the block's face and size at weight 700, an emphasised run is the same font through a shear, and both are scaled by the block's text style. A relative link resolves against the quilt it came from. List mode and Discover end in one quiet centred row — The Label · About · Privacy · Terms — in the last section's footer, opening its page as a sheet. That is the footer strip's whole job here; it is not a web footer, and it is not a menu, so it wears no list-row chrome.

### Docked Profile

The patch's own profile opens in a native sheet over the surface that opened it — quilt, map, list, search, or Discover. At rest the sheet is the profile's head — cover, name, counts worded as the web words them ("3 Following · 32 Upcoming Events"), tags, the state the patch wears, description — laid out as the web's own head and set edge to edge as the sheet's face, the way a place card is in Maps. The patch's design is a cover band (its block cropped the way the card strip crops it, at least 160pt, growing with a long name) under a scrim rising from the foot, with the name and counts in white on the scrim; the acts ride the cover in Liquid Glass — the overflow (website, share) as a glass disc at the top corner, Follow and Join as glass capsules under the counts, the one that leads tinted in the accent — because glass is what lets a control sit on a busy design without a band behind it (a material stands in where the system has no glass). Everything read rather than pressed sits under the band on the surface, with a hairline where the glimpses begin. The sheet's rounded top is its only corner; plus a 96pt cut of the first glimpse, which is the invitation to pull. Pulled up it is full screen, and the pull is what fetches the rooms. Tapping behind dismisses at rest; the glass close at the cover's top-left and the handle work at any height. There is no bar and no title: the cover says what this is. The underlying discovery state remains intact.

The head wears state, never a button standing in for it: a moved patch's forwarding address (which opens the read-only remote view when it names a patch on another quilt), "No one runs this patch yet" on a community listing, and an "Amended lining" badge on a patch whose lining is its own writing. Following and joining are native controls under the counts (see "Following" below); claiming stays on the website and voting lives on a proposal's own screen (see "Voting and discussion") — there are no disabled pretend controls in the head.

Below the head are four glimpses in the web's order — About, Events, Members, Governance (ADR 042) — and each heading is itself the door into that room. A member or an admin of the patch has a fifth, Noticeboard, with the newest three notices under it (see "Noticeboard"); nobody else is shown it at all. There is no door named for a container. About is the one heading that names identity rather than a room, so it stays inert: website, the patch's own links, its address with Apple Maps directions, and the atproto handle its claim proved, written past tense. Events shows three, bounded by `from=now` so a section headed Upcoming can only hold what is, and admits the rest as "N more upcoming"; its screen opens on Upcoming and offers what already happened as a second, explicit request, with a Subscribe sheet offering the ICS (`webcal:`) and RSS addresses on a public patch. Members shows a few people and their roles; a withheld roster collapses the glimpse and its screen says the patch doesn't publish its list — never that it has no members — while the counts stay public. Governance shows published documents and recent proposals over an overview of how the patch decides, who leads, and its council's chairs; proposals and the record are absent, not empty, where the patch publishes neither. Every empty state distinguishes "nothing yet" from "not published".

### Discover

Asks one question — "What are you drawn to?" — with the eight most-worn tags on this quilt (counts shown here and nowhere else) and "Show all tags (N more)". The counts are the quilt's own `node_count` from the `tags` vocabulary, which is whole-quilt and public; where that endpoint does not answer they are derived from the patches in hand, so a shortlist is never blank. Ranking is count descending, ties A to Z. A curated term no patch wears is dropped rather than printed as a zero — the same array is the filter sheet's vocabulary, and a chip that can only empty the quilt is worse than an absent one.

The answer has two halves, as the web's does. **Patches you might like** lists what wears the picked tags, the ones with something coming up first — read from the upcoming-events feed rather than claimed — then in quilt order. Under it, **Show the rest of the quilt (N)** folds everything else away behind one disclosure, counted and ordered the same way: the answer is a shortlist, not a verdict on the rest. "Show me everything instead" is one list with no remainder. A row is a compact patch card — the patch's own tile, its motif disc and name, its counts, its tags, its next event, and a **Moved** chip where the patch has a `moved_to`, so the fact is visible before anyone walks into an address that has moved. Each row opens the docked profile.

The question itself is the one place outside a name where the display face is allowed: it is not a screen naming itself, but it is the single sentence the app says in its own voice, it is five words nobody reads at length, and asking it is the whole reason the surface exists. The answer's headings stay Space Grotesk.

Following is native, and the sentence that used to send people away is the way in: signed out, "Following needs an account — reading never does." opens the sign-in sheet rather than the quilt's `/login`, and the docked profile's equivalent line is "Sign in to follow or join." Signed in, neither sentence appears — the heart on each row is the offer, and the profile's own control sits in its head.

### Orientation

One card, over the foot of the quilt, the first time a quilt is opened: what a quilt is, what this one promises, **What is Patchwork?** into the About page, and "I'll lurk for now" as a worded decline. It is an overlay, never a sheet — a modal would have to be dismissed before the quilt could be looked at, which is backwards for a card whose content is that reading costs nothing. It is the one card made of material rather than `pwSurface`, for the same reason: it floats over a quilt that pans and opens underneath it, and an opaque panel over moving cloth reads as the modal it exists in order not to be. Its hairline is still `pwBorder`, and the quilt names itself on it in the display face. It may sit over the canvas, never over a control, and the quilt pans and opens underneath it. Either answer is an answer: the card is offered once per quilt, remembered in `UserDefaults`, and never shown again.

### Events

- **The list:** one flat, grouped `List`, soonest first — no day headers, which made a quiet week read as a wall of empty headings. Each row is when (the event's own zone, accent-tinted), what, where, and whose, with "Community-submitted" beside the patch name where the patch is unclaimed. A cursor "Load more events" sits at the foot; pull to refresh.
- **The date filter:** one row at the head of the list opens a `Menu` holding a `Picker` of the web's presets — Any date, Today, Tomorrow, This weekend, This week, Next week, This month — with the live one checked, and a Custom range… that opens a sheet of two system `DatePicker`s. The presets resolve in the quilt's own time zone, not the reader's. The quilt's tag chips and search chip narrow the calendar too, through the event's host patch, so the Filter button is on this bar as it is on the canvas's.
- **Empty states:** two, and they say different things. A filter that empties the list is standing state — "No events match your filter" with a **Clear filter** button beside it. An empty calendar is not a mistake and gets "No upcoming events" with no action. In My Quilt both name the lens and add **Show the whole quilt**. A patch's own calendar is never scoped.
- **Badges:** a tier chip (`Followers`, `Members only`) and `Community-submitted` are quiet outlined capsules in caption-2 semibold, secondary foreground, `Color(.separator)` border. A public event wears nothing — a chip on every row says nothing at all. Status wears words, never a colour.
- **The detail:** title, "Hosted by {patch}" as a door into the docked profile, badges, then "with X" capsules for confirmed links and cross-quilt mentions as external doorways. When and where carry the `ends_at` range (same-day reads as one date), the event's zone, the recurrence caveat, and the location. A flyer is a full-bleed `AsyncImage` row; coordinates earn a still, non-interactive `Map` with a marker plus **Open in Maps** and **Directions**. Actions close the page: Add to calendar, "Tickets & details on {host}" where the source says so, and the quilt's own web page. Nothing authenticated appears — no submit, edit, or RSVP.
- **Add to calendar:** a `Menu`, so opening it commits to nothing; the calendar is only asked for once **Add to Calendar** is chosen, which presents the system `EKEventEditViewController`. **Share calendar file** hands the quilt's `.ics` to a share sheet for a reader who keeps their calendar elsewhere. Hidden while a submission is awaiting review.
- **Subscribe:** a patch's own events screen carries a Subscribe menu in the bar — the `webcal:` calendar subscription and the RSS feed.

#### Posting and suggesting

- **The door** is worded as the outcome, never the patch's state, and exactly as the web's patch bar and profile glimpse word it: **New event** where the reader posts directly, **Suggest an event** where the event will be reviewed. It sits in two places — the patch calendar's bottom bar (a plus and the words, because the words are the point and the top bar already holds Subscribe and Done; icon-only it could not say which of the two it was), and as an ink row with its own glyph under the events of the profile's Events glimpse — and it is absent wherever the answer is no. Signed out it is the sign-in sheet, labelled "Suggest an event", the way the heart on a card is; it appears signed out only where a stranger would be taken, so the sheet never leads to a form that refuses.
- **The rule** is the web's `eventPostingRight`, ported as `EventPosting.right` and read from what the app holds: signed in; the instance admin posts anywhere; a patch that has moved takes nothing from outside but its own members and admins still post; on an unclaimed patch a trusted contributor (`viewer_trusted` on the `nodes/{slug}` envelope) posts and everybody else suggests while the quilt's `submissions_enabled` is on; on a claimed patch members and admins post, and everybody else suggests only where the patch says `accept_event_suggestions`. A follower is a visitor, and so is a pending request — the standing must be an active member or admin.
- **The form** is a sheet in the step pattern: the heading in the display face ("New event" or "Suggest an event"), one muted sentence ("Suggest an event for {patch}. It will be reviewed before it appears." or "Add an event for {patch}. It appears as soon as you save it."), then the fields in the web's order, each a small muted label over a `fieldStyle()` field: Title, Description, Who can see this (posting directly only), Location ("Where is this happening?"), Event page, Image address, Describe the image (asked only once there is an address), Starts, and an "Add an end time" switch that reveals Ends. Cancel leads the bar; the act — "Create event" or "Suggest event" — is a filled button with a white label in the bar at the foot, where no keyboard covers it, and waits for a title. The refusal sits under the fields, the server's own sentence with its first letter raised; a moved patch's refusal carries its new home as an exit link.
- **Time belongs to the place** (web ADRs 045, 067): the pickers are set to the patch's zone (`nodes/{slug}` `timezone`, else the quilt's), and "Times are in America/New York, this patch's timezone." is said under them only where that clock differs from the device's. Starts opens on the next whole hour. The times travel as UTC instants in the web's own shape and no `timezone` is sent — the event inherits its patch's. There is no override control and no recurrence.
- **The tier's ceiling:** Public · Followers · Members only as a segmented control, only when posting directly — a suggestion is public whatever it asks for, so nothing is offered or sent. Where the patch's `follower_permissions.events` is off, Followers is not offered and one muted line says the patch set it.
- **After:** a post closes the form and opens the event's page from wherever the door was, with the calendar or glimpse behind it read again. A suggestion replaces the form with the web's card — "Submitted for review", "The {patch admins | quilt admins} will look at it. Your event will appear on the calendar once it's approved." — and one Done. A pending suggestion is on no list, so nothing tries to show it anywhere else.
- **Not here, deliberately:** editing and deleting events, event links, asking to be a trusted contributor, the form that picks any patch, RSVP, the CSV upload, and a map picker for coordinates. They stay the website's, and nothing stands in for them.

### Voting and discussion

A proposal is read and decided in one place: the proposal's own screen, reached from the Governance room, from the profile's Governance glimpse, and from a notification about it. It reads top to bottom as cards on the ground, the web's phone layout without its tabs — the status banner, then what this is (title, the outcome badge, "Proposed by", "Applied by" for a direct change, or "Opened by this patch’s election calendar"), "Why this change", the vote or the ballot, and the discussion.

- **The banner** is the web's `ProposalStatusBanner`, one sentence chosen off the state (and an election's phase), with the time left said once — "4 days left", days rounded up, hours down, minutes up — and "Cast your vote below." only where there is a vote below for this reader. An advisory vote says "The maintainer decides." in the same breath.
- **The vote card** is data first: approve and reject filling a bar over the whole count, abstentions included, with a thin mark at the quorum; the counts; the quorum sentence (met, not yet met, not met once the window has run, none, or "This vote advises; it does not decide."); the threshold; and the terms — "Rules as of Sep 26", with "You can vote here from October 3" or "Voting requires 30 days’ membership" where the bar in force is holding the reader back. The bar's fills and a voter's value are the system's green and red, because they are data, as the web's are; no control wears them. "Show voters (n)" opens the record, a ballot from somebody who has left marked "not counted", with the footnote that says why.
- **The three buttons** — Approve · Reject · Abstain — equal width, 44pt, under the counts, only where the server says `can_vote` and the vote is open. The vote that is in is the filled one, in the one tint whatever its value, with its past tense ("Approved"); the other two are outlined, and tapping one changes the vote with no confirmation and no toast. The filled button moving is the confirmation. All three wait with a spinner while the call is out, and the proposal is read again after every vote, because a sole voter's ballot settles it inside the request. A refusal is the server's own sentence where the buttons were ("Your vote was not recorded." where it said nothing).
- **The bar at the foot** is the web's sticky vote bar: once the card's buttons have scrolled away, the compact tally ("5✓ 1✗ · 4d") sits over the same three buttons in the present tense, the current one filled, on the surface with a hairline. It steps aside while a comment is being typed.
- **An election** is a ballot, not a vote: approval voting over a slate. "Nominations" / "The ballot" / "Result" with its seat count, the web's ledes, when standing closed, the turnout, and a row per candidate — the box at its leading edge is the only vote control ("Approve {name}" to VoiceOver), and the name beside it is only a name. Tick as many as you like; "Save my ballot" sends the whole set and becomes "Update my ballot", with "Your ballot is in. You can change it until voting closes." under it. "Take part without approving anyone" is an ink act, for the member who is turning up for quorum. The ballot closes on the device when the clock does, whatever the server's sweep has not got to. While nominations are open a member may stand (a statement of up to 500 characters, counted as the server counts them), withdraw, or put another member forward from a picker of the roster.
- **The discussion** is headed "Discussion (n)", counting replies. A card is the author, how long ago, the comment as Markdown, the six reactions in the web's fixed order — 👍 👎 ❤️ 🤔 🎉 👀 — and Reply, Edit and Delete as small ink acts. Replies nest one level under the comment they answer, because the server lists no deeper: only a top-level comment is offered Reply. Edit is the author's alone; Delete is the author's or a patch admin's, behind a confirmation that says when replies go with it ("Its 2 replies go with it."). There is no tombstone and no "edited" mark; the thread is read again after every write. A reaction the reader holds wears the tint as a control's state. The composer — "Add a comment…" and a Comment button that waits for words — closes the card.
- **Who sees what.** Signed out: no buttons, no composer, and one quiet door under the terms, "Sign in to vote", which is the sign-in sheet. A follower: "Become a member to vote." and no door (joining lives on the profile); the composer and the reactions only where the patch lets followers take part, checked before anything is drawn. A member inside the tenure bar: the terms line already says when, and nothing more. A closed, lapsed, withdrawn, waiting or elsewhere proposal: the banner says so and there are no buttons; the discussion stays open, because the server keeps it open. A direct change has no vote card at all. A record kept to the room is "not public" to anybody outside it.
- **The governance room** leads with what is owed: "1 proposal needs your vote" (the overview's `needs_vote`) as a door into the open proposals, and a contest taking names as a door into it. A proposal's row says how long it has ("3d left", "Voting ended", "waiting on the maintainer", or how it ended) and, where ballots are in, a small approve-against-reject bar with the two counts.
- **Not here, deliberately:** proposing a change, withdrawing one, a maintainer's approve / decline / apply / ask the members, revisions, and the amendment's diff. They stay the website's; the room says "Proposing a change happens on this quilt’s website." and nothing stands in for the rest.

### Noticeboard

A patch's noticeboard is its members' and admins' room and nobody else's (web ADR 081): "a noticeboard with replies, not a feed, and not a forum". The web keeps it as a workspace tab only they are shown; here the profile is the workspace, so its door is a fifth glimpse that only they see. Everybody else is shown no door rather than a locked one — the quilt answers the same 404 whether or not there is a board, so the profile does not say either.

- **The board** is a list of headings, newest first: the title, "Rowan Hale · 3h ago", a muted "members told" pill where the author rang the bell, and what the replies are doing — "2 replies" while they are taken ("0 replies" included, because it says replies are open), or a "replies off · 1 kept" pill once they are not. No excerpt, no image, no unread mark, no sort and no filter: a board waits for people to walk in. The line at its head is the web's — "Read by this patch’s admins and members, and nobody else." — with "Its admins put up the notices." where the patch keeps posting to its admins. "Older notices" is an ink act while there is a cursor.
- **Put up a notice** rides the bar at the board's foot, in words, and only where the server says `may_post`. The form is a sheet: Title, Notice with a Write / Preview switch, Image address, Describe the image once there is an address, then the two switches a new notice has — **Take replies**, starting where the patch starts it, and **Tell members**, off, with the web's sentence about what each does. The act is at the sheet's foot. Putting one up opens the notice itself, which says "Notice put up" (or "…and members told") at its head.
- **A notice** reads top to bottom: title, who and when, its pills, the one image (pointed at, never kept; its description is what is shown if the host stops serving it), and the body as Markdown in which a single return is a line break, as the web renders it. Then its acts as ink rows, each only where it is this reader's: Edit (the author), Switch replies off / on and Take down (the author or a patch admin), Report (anybody but the author). Take down asks first and says how many replies go with it. A switch says what it did in the line at the head: "Replies are off. Existing replies stay."
- **Replies** are flat and oldest first, under a heading that counts them — the notice's own count until the last page is in, so a long thread is not reported as its first twenty. A reply is its author, how long ago, and its words as Markdown; Remove on your own (and on anybody's for a patch admin), which asks first; Report on anybody else's. The box is there while replies are on, and "Replies are off on this notice." is there when they are not. Nothing is drawn before the server has answered.
- **A report** is a sheet: the web's seven reasons, room to say more, and one sentence about where it goes — "Reports about notices and replies go to this patch’s admins." The web's shared dialog says "the instance admins" here, which is true of every other kind of report and not of this one.
- **A notice that is not there** — taken down, or in a room the reader has left — says so in one line rather than as an error: "This notice isn’t on the board."
- **Not here, deliberately:** who may put up notices, where "Take replies" starts, and the report queue are a patch admin's and stay the website's, and a notification about a report still exits to them. Editing a reply is not offered because the web does not offer it.

### Navigation

Use SF Symbols, `TabView`, `NavigationStack`, a re-grounded `List`, a card stack where the content is patches, `Map`, native sheets, and system materials. Quilt choice is always explicit; Lancaster is a directory entry, never an implicit launch selection. Quilts the instance names as neighbours appear in the picker under Connected quilts as doorways to their own inspect-and-confirm.

## Do's and Don'ts

- **Do** use the `Palette` tokens for ground, surface, hairline and text, and semantic system colours wherever a system component owns them; use Dynamic Type, SF Symbols, VoiceOver labels, safe areas, and 44pt targets.
- **Do** reach a colour through `Color.pwGround` / `.pwSurface` / `.pwBorder` / `.pwText` / `.pwTextMuted` / `.pwAccent`, never a literal, `Color.accentColor`, or a second definition of the same value.
- **Do** set type through `Font.pw.*`, so a screen grows with Dynamic Type in the bundled faces and falls back to SF Pro as one piece if they are ever missing.
- **Do** give a patch its tile wherever it is named outside the quilt: the miniature is the same drawing, not a second decoration of it.
- **Do** preserve placement order, repack filtered subsets, and share one filter state across Quilt, Map, and List.
- **Do** honor Reduce Motion for repacking and native transitions.
- **Do** preserve the active viewport and filters while a profile is open.
- **Don't** invent appearance: a tile is what the patch chose or what the hash assigned, and an unknown key falls back rather than being guessed at. Don't paint names onto fabric, scale marks or seam ink with the quilt, or add hand lettering or generated raster assets.
- **Don't** mean status with colour: identity wears the patch's own colour, status wears a neutral disc. Identity is not a tint either — the quilt mark that stands in for a missing icon is ink.
- **Don't** replace native controls with web-shaped buttons, custom global navigation, or hover-only affordances. A card is not a licence to restyle the system: materials, sheets, the tab bar and the segmented pill stay the platform's.
- **Don't** add gradients or a second elevation step beyond the card's one soft shadow; a surface and a hairline do the work. Don't tint a neutral: one tint means action, and nothing else may.
- **Don't** colour interactive text. A link is ink with an exit arrow, a text door is ink with a chevron, and a link inside prose is underlined — the tint fills controls.
- **Don't** set Shantell Sans on anything a person has to read at length; it is a name's voice, not a paragraph's.
- **Don't** silently select a quilt, and don't draw an authenticated control for a reader who is not signed in: Follow, Join, the standing marks and their exits, and the Dashboard tab appear only when there is a session, and every place that used to be a door out to the website's sign-in is now a door into the native sheet. What the app has not built is still not drawn at all — deciding or applying a proposal and its revisions, a patch's settings pages, RSVP and the quilt admin's queues remain website links or nothing; creating, suggesting and claiming a patch, answering an invitation, posting, suggesting, editing and deleting an event, proposing and withdrawing, voting, an election's ballot and standing in it, a proposal's discussion, a patch admin's queues, and notifications and their preferences are native.
