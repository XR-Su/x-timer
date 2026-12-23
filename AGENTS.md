# X Timer

## Build and verify

- Use the Release `xcodebuild` command in [README.md](README.md#构建和安装). `XTimer` is the scheme; the product is `X Timer.app`. There is no test target or CI workflow. Smoke-test the built `.app` from its menu-bar item; notification delivery requires macOS permission.
- The Xcode project lists sources and resources explicitly. When adding files, register them in the appropriate build phase in `XTimer.xcodeproj/project.pbxproj`.

## App wiring

- `XTimer/AppDelegate.swift` is the AppKit `@main` entry point. It runs as an accessory app (`LSUIElement`), hosts the SwiftUI `TimerPanel` in an `NSPopover`, and owns the ticker, wake handling, and notifications. Closing the popover resets navigation, not the countdown.
- `TimerModel` derives remaining time from a deadline so sleep and delayed ticks do not extend the countdown. For deterministic checks, pass explicit dates to `toggle(at:)` and `refresh(at:)`, inject an isolated `UserDefaults` suite, and count calls to `onFinish`. Only presets and their default persist across launches.
- For app icon changes, edit `XTimer/AppIcon.svg` and regenerate `XTimer/AppIcon.icns` with `sips` and `iconutil`; Xcode copies the `.icns` without converting the SVG. `CFBundleIconFile` comes from the partial `XTimer/Info.plist`; menu-bar symbols are separate, in `AppDelegate.swift`.
