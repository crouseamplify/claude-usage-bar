# Settings window with toolbar tabs

Status: approved 2026-12-29
Release: after 1.3.3, on its own branch

## Goal

Replace the single long Settings form with a tabbed window that has an icon for
each group of settings and follows Apple's current guidelines for Mac settings
windows (https://developer.apple.com/design/human-interface-guidelines/settings).

## Panes

| Pane | SF Symbol | Contents |
|---|---|---|
| General | `gearshape` | Launch at Login; Menu bar shows (Tokens + Cost / Icon only); Refresh (Every 30 seconds / When opened / Manually) |
| Tokens | `number` | Input, Output, Cache read, Cache write; 7-day and 30-day totals under each token count |
| Spend | `dollarsign.circle` | Today's estimated spend, with 7-day and 30-day totals nested under it; Today's spend by model |
| Charts | `chart.bar` | 7-day and 30-day cost charts |
| About | `info.circle` | App name, version, Check for Updates, Acknowledgements |

## Behavior

- The toolbar always shows all five panes and highlights the current one.
- The window title is the current pane's name.
- The window resizes to fit each pane. Minimize and maximize are dimmed.
- Settings reopens on the last pane used; the first time, it opens on General.
- Settings opens from the menu item and with Command-comma, as it does today, and
  comes to the front.
- Token descriptions are visible under each switch instead of only on hover.
- The 7-day and 30-day spend switches are disabled when today's spend is off,
  because the menu hides those totals in that case. Their saved values are kept.
- Check for Updates runs the same update check as the menu item.
- The version comes from the app bundle instead of being typed into the code.

Existing settings keep their storage keys and defaults, so nobody's choices reset.

## Approaches

- **A. Toolbar tabs (chosen).** The layout Apple describes for Mac settings
  windows, and compact enough for 14 settings. The Charts pane is sparse.
- **B. Sidebar.** Resembles System Settings and leaves room to grow, but needs a
  larger window and is not the pattern Apple describes for app settings.
- **C. Tabs with a live menu preview.** Shows what each switch does, but takes the
  most work and needs a scrolling pane. The preview could be added to A later.

## How it is built

- Use SwiftUI's `Settings` scene containing a `TabView`, not a custom tab bar, so
  macOS supplies the toolbar, title, window buttons and current visual style.
  This replaces the `WindowGroup` with id `settings` in `App.swift`.
- Each pane is a small view with a grouped `Form`. The selected pane is stored with
  `@AppStorage`.
- Keep macOS 13 support. Open the window with `openSettings` on macOS 14 and later,
  and with the `showSettingsWindow:` action on macOS 13.
- Pass the existing updater to the About pane.
- Remove the `openSettingsFromMenu` notification. Nothing posts it, and its handler
  opens the window being replaced.

## Depends on

The Makefile change that stamps the app with the real SDK version. macOS uses that
version to decide whether an app gets its newest design.

## Out of scope

New settings, a live preview, and dropping macOS 13.

## Added during the build

A link to Anthropic's prices on the Spend pane, a layered app icon, and menu changes
to match current macOS guidelines: system background, inset highlights, larger chart
labels, better contrast, VoiceOver labels, and a login prompt in the menu instead of
an alert at launch.

## Done when

- `make app` succeeds, and in the built app every setting works from its new pane.
- Existing choices are still in place after updating from the previous version.
- The title, window size and highlighted button follow the current pane, and the
  last pane is restored after quitting and reopening the app.
- Settings opens in front from both the menu item and Command-comma.
- The About pane shows the version from the app bundle.
- Light and dark mode both look right.
- The macOS 13 path compiles. Running it needs a Mac on macOS 13; if none is
  available, the release goes out with that path untested and says so.
