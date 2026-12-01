# HelloCloud

A minimal SwiftUI sample app with one unit test (`HelloCloudTests`) and one UI test (`HelloCloudUITests`) so anyone can test the full Linux build + simulator test loop without private app code.

## Targets

- `HelloCloud` (`com.example.hellocloud.app`) — SwiftUI counter screen using `@Observable` (`CounterModel`) and accessible controls (`hello.title`, `hello.count`, `hello.increment`, `hello.reset`)
- `HelloCloudTests` — XCTest unit test verifying counter increment and reset logic
- `HelloCloudUITests` — XCUITest UI test launching the app, tapping `Increment` twice, tapping `Reset`, and asserting UI labels

## Build and test on macOS (baseline)

```sh
xcodebuild test \
  -project HelloCloud.xcodeproj \
  -scheme HelloCloud \
  -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro'
```

To regenerate `HelloCloud.xcodeproj` after editing `project.yml`, install [XcodeGen](https://github.com/yonaskey/XcodeGen) and run `xcodegen generate`.

## Build and test on a Linux GCP VM

From the repository root on the provisioned Ubuntu 24.04 VM:

```sh
REPO_DIR="$PWD/examples/HelloCloud" \
APP_PROJECT=HelloCloud.xcodeproj \
APP_SCHEME=HelloCloud \
bash scripts/build-and-test.sh
```
