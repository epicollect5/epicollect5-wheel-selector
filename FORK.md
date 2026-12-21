# Fork notes

This repository is the Epicollect5-maintained wheel selector. It is a
standalone copy of Jason Amy's
[`cordova-wheel-selector-plugin`](https://github.com/jasonmamy/cordova-wheel-selector-plugin)
(released as 1.1.7 in 2022, MIT), not a GitHub fork.

## Base

- Upstream: `jasonmamy/cordova-wheel-selector-plugin`
- Base release: `1.1.7` (`af41a81`), plus the README-only `4c326a7`
- Licence: MIT (see `LICENSE`)

## Epicollect5 changes

Android:

- Include the upstream API 29+ `NumberPicker.setTextColor` fix.
- Brand the dialog actions: `#673C90` in light, `#B39DDB` in dark.
- Explicit light/dark wheel text colours.

iOS:

- Replace the 44pt toolbar on iOS 26+ with Liquid Glass capsule actions and a
  title that takes the remaining space (fixes the trailing action being
  clipped and the fixed 180pt title item).
- Honour the `theme` option with an explicit interface style instead of
  relying only on the window's appearance.
- Replace `UIPopoverController` with `UIPopoverPresentationController` on
  iPad, keep the popover in compact widths, and keep it centred on rotation.
- Cancel the picker on interface rotation instead of leaving it laid out for
  the previous size (the modal view follows its superview's size).
- Read the host size and safe-area inset from the controller's web view
  instead of `UIScreen` / deprecated `keyWindow`.
- Keep the iPhone dimmed backdrop non-dismissible; only the actions close the
  picker.

The iOS 26 layout follows the MIT-licensed fixes in
[`cognifit/cordova-wheel-selector-plugin`](https://github.com/cognifit/cordova-wheel-selector-plugin)
(commits `9641983` and `db6d61e`, October 2026), adapted to
Epicollect5's colours and to Capacitor 9's controller view.

## Merge policy

Upstream has had no release since 1.1.7 (2022) and no code changes since
`4c326a7` (a README fix). This repository is therefore the source of truth.
If upstream revives, add it as a remote and cherry-pick the relevant changes
manually rather than merging the whole branch.

Keep the Cordova plugin id `cordova-wheel-selector-plugin`, the Android package
`com.wellseek.cordova`, and the `window.SelectorCordovaPlugin` API stable;
consumers (including Epicollect5) depend on them. The npm package name is
`epicollect5-wheel-selector` and is private.

## Releases

Tags use the form `v<version>-ec5.<n>`, for example `v1.2.0-ec5.1`. Consumers
should pin a tag, not a branch.