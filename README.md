<div align="center">
  <a href="https://tury.dev"><img src="https://tury.dev/logo.svg" alt="Turystack" width="88" height="88" /></a>
  <h1>@turystack/native-reviewer</h1>
  <p>react-reviewer for iPhone and Android apps: mark any part of a screen on the device and leave a comment for an agent to resolve.</p>
  <p>
    <a href="https://www.npmjs.com/package/@turystack/native-reviewer"><img src="https://img.shields.io/npm/v/@turystack/native-reviewer" alt="npm version" /></a>
    <a href="https://github.com/turystack/native-reviewer/actions/workflows/typecheck.yml"><img src="https://github.com/turystack/native-reviewer/actions/workflows/typecheck.yml/badge.svg?branch=main" alt="Typecheck and Lint" /></a>
    <a href="https://github.com/turystack/native-reviewer/actions/workflows/tests.yml"><img src="https://github.com/turystack/native-reviewer/actions/workflows/tests.yml/badge.svg?branch=main" alt="Tests" /></a>
    <a href="https://github.com/turystack/native-reviewer/actions/workflows/ios.yml"><img src="https://github.com/turystack/native-reviewer/actions/workflows/ios.yml/badge.svg?branch=main" alt="iOS" /></a>
    <a href="https://github.com/turystack/native-reviewer/actions/workflows/android.yml"><img src="https://github.com/turystack/native-reviewer/actions/workflows/android.yml/badge.svg?branch=main" alt="Android" /></a>
    <a href="https://github.com/turystack/native-reviewer/actions/workflows/build.yml"><img src="https://github.com/turystack/native-reviewer/actions/workflows/build.yml/badge.svg?branch=main" alt="Build" /></a>
    <a href="https://github.com/turystack/native-reviewer/actions/workflows/tests.yml"><img src="https://img.shields.io/badge/typescript%20coverage-%E2%89%A585%25%20per%20file-brightgreen" alt="Coverage of at least 85% in every file" /></a>
    <a href="https://www.swift.org"><img src="https://img.shields.io/badge/Swift-F05138?logo=swift&amp;logoColor=white" alt="Swift" /></a>
    <a href="https://kotlinlang.org"><img src="https://img.shields.io/badge/Kotlin-7F52FF?logo=kotlin&amp;logoColor=white" alt="Kotlin" /></a>
    <a href="https://www.typescriptlang.org"><img src="https://img.shields.io/badge/TypeScript-3178C6?logo=typescript&amp;logoColor=white" alt="TypeScript" /></a>
    <a href="https://github.com/turystack/native-reviewer/blob/main/LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT license" /></a>
  </p>
  <p>
    <a href="https://github.com/turystack/native-reviewer#readme">Documentation</a> ·
    <a href="https://www.npmjs.com/package/@turystack/native-reviewer">npm</a> ·
    <a href="https://github.com/turystack/native-reviewer/issues">Issues</a>
  </p>
</div>

## What it solves

A Review button over an app in development. A mark becomes the same JSON record [`@turystack/react-reviewer`](https://github.com/turystack/react-reviewer) writes, in the same `.review/` folder, so an agent resolves both the same way.

- **The same contract:** the server is react-reviewer's own, and the three sides are tested with the files in `contract/`.
- **Nothing to add to a screen:** elements come from the accessibility tree, and components from the names in the code.
- **Development only:** a release build has none of it.

## Installation

```bash
pnpm add -D @turystack/native-reviewer
```

Both platforms read it from `node_modules/@turystack/native-reviewer`.

**iOS** (18 or later): the Swift package `ios/NativeReviewer`, and one line in the app's `init`, before any view is made. `Info.plist` needs `NSAllowsLocalNetworking`.

```swift
import NativeReviewer

init() {
    NativeReviewer.start(app: "shop")
}
```

**Android** (10 or later): the Gradle module `android/nativereviewer`, from `debugImplementation`, and one line before `setContent`, from the `debug` source set. A debug build needs `usesCleartextTraffic`.

```kotlin
NativeReviewer.start(application, app = "shop")
```

## Open

At the root of the project:

```bash
pnpm native-reviewer
```

It writes to this computer's disk, which an app cannot do. The button shows up on the app while it is open, and goes away with it. The simulator reaches it directly; for Android, it runs `adb reverse` on each emulator or phone on the cable. An iPhone out of the simulator does not reach it.

| Option | Default | What it does |
|---|---|---|
| `--port` | `4748` | Where the apps find it. Give the same one to `start` |
| `--directory` | `.review` at the workspace root | Where the records go |
| `--cases` | `cases` in the folder of the records | Where the test cases are |

## Use

1. Press **Review**. The screen stands still, dialogs included. Drag the button if it is in the way.
2. Slide a finger: what is under it lights up, with its name above. Let go to choose it. **Larger** and **Smaller** go to what is around it and back.
3. Or choose **Area** and drag, or **Whole page**.
4. **Comment**: write it and choose how far it reaches, only here or everywhere that component is used. After it is saved, you can go on marking the same screen.
5. **Exit** goes back to the app, as it was. To mark another screen, go to it and press **Review** again.

The bar also has **List**, **Cases**, **Note** and **Done**, as on the web. Green is a mark still open, and purple is one to check.

## What is different in a record

The fields are the ones of react-reviewer. These carry what an app has instead of a page:

| Field | In an app |
|---|---|
| `url` | `shop://ios/orders`: the app, the platform and the screen |
| The path in it | From the name of the screen in the code: `SeaSessionRequestPage` or `…Screen` is `/sea-session-request`. The same on both platforms, so a test case goes for both |
| `element.selector` | By `testId` and position: `[testId="orders"] > Item:nth-of-type(2) > Button` |
| `component_files` | The file that declares the component, found by its name in the workspace. Missing when there is no telling |
| `scroll` | Always empty |

A case's `open` address does nothing here: go to the screen, then open the cases.

## Limits

- **SwiftUI does not name every view.** The element is always right; the components around it may miss one. A row written straight in a `List`, with no `ForEach`, has no name, and before iOS 26 what is inside a stack or a loop may have none.
- **It reads SwiftUI through debug and private APIs**, in debug builds only. A new iOS may need a fix here.
- **A map or a video** may come out blank in the screenshot.
- **What a password field holds** is never read.

`NATIVE_REVIEWER=off` in the environment turns the iOS button off for a launch.

## Documentation

This README is the whole reference.

## Development

```bash
pnpm typecheck && pnpm check && pnpm test
cd ios/NativeReviewer && swift test                          # on the Mac, no simulator
cd android && ./gradlew :nativereviewer:testDebugUnitTest    # on the JVM, no device
```

## License

[MIT](https://github.com/turystack/native-reviewer/blob/main/LICENSE) © Turystack
