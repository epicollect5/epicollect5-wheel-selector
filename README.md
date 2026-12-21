# Epicollect5 wheel selector

Native Android/iOS wheel selector for Cordova or Capacitor projects, maintained
by Epicollect5. It is a standalone repository based on Jason Amy's
[`cordova-wheel-selector-plugin`](https://github.com/jasonmamy/cordova-wheel-selector-plugin)
1.1.7 (MIT). See [FORK.md](FORK.md) for the base commit, the patch set and the
merge policy.

The plugin keeps the original Cordova plugin id
(`cordova-wheel-selector-plugin`) and the `window.SelectorCordovaPlugin` API, so
it can replace the upstream package without changing application code.

## What this fork changes

- **iOS 26+**: the picker uses Liquid Glass capsule actions instead of the old
  44pt toolbar, whose fixed 180pt title item clipped the trailing action. The
  title takes the remaining space and shrinks or truncates instead of pushing
  the buttons off-screen.
- **iOS**: the picker follows the `theme` option (`light` / `dark`), uses the
  web view's size and safe area, and uses a modern popover presentation on
  iPad instead of the deprecated `UIPopoverController`.
- **iOS**: rotating the interface cancels the picker instead of leaving it laid
  out for the previous size.
- **Android**: the upstream API 29+ text-colour fix is included, and the
  dialog actions use the Epicollect5 brand colour in light and dark themes.
- The dimmed backdrop on iPhone is intentionally **not** tappable: only the
  actions dismiss the picker.

## Installation

The package is private and is consumed as a git dependency:

```bash
npm install github:epicollect5/epicollect5-wheel-selector#v1.2.0-ec5.1
npx cap sync
```

For a Cordova project:

```bash
cordova plugin add https://github.com/epicollect5/epicollect5-wheel-selector.git#v1.2.0-ec5.1
```

## Usage

```js
window.SelectorCordovaPlugin.showSelector(
    {
        title: 'HH:mm:ss',
        items: [
            [{ description: '00' }, { description: '01' } /* ... */],
            [{ description: '00' }, { description: '01' } /* ... */],
            [{ description: '00' }, { description: '01' } /* ... */]
        ],
        defaultItems: {
            0: '09',
            1: '30',
            2: '00'
        },
        positiveButtonText: 'Confirm',
        negativeButtonText: 'Dismiss',
        theme: 'light',
        wrapWheelText: true,
        fontSize: 16
    },
    function (results) {
        // [{ index: 9, description: '09' }, ...]
        console.log(results);
    },
    function () {
        // dismissed
    }
);
```

### Options

| Option | Type | Default | Notes |
| --- | --- | --- | --- |
| `title` | string | `' '` | Centred title; omitted when empty. |
| `items` | array | `[]` | One array per wheel; each entry is an object with `description`. |
| `displayKey` | string | `'description'` | Key read from each item. |
| `defaultItems` | object | `{}` | Selected value per column, keyed by the column index. |
| `theme` | string | `'light'` | `'light'` or `'dark'`. |
| `wrapWheelText` | boolean | `false` | Android wheel wrapping. |
| `positiveButtonText` | string | `'Done'` | Confirm label. |
| `negativeButtonText` | string | `'Cancel'` | Dismiss label. |
| `fontSize` | number | `16` | Title and wheel font size. |

`hideSelector(success, error)` closes the picker programmatically. It reports
the same dismissed result as the cancel button.

## Platform notes

- iOS 16+ and Android 10+ (the Android text-colour path uses
  `NumberPicker.setTextColor`, API 29+).
- There is no browser implementation; use the platform's HTML input on the web.
- The title is not a `UIBarButtonItem` on iOS 26+, so it does not participate
  in action-button layout.

## License

MIT. See [LICENSE](LICENSE). Upstream copyright belongs to Jason Amy; the iOS
26 layout follows CogniFit's MIT-licensed fork (see [FORK.md](FORK.md)).