# Does Flutter or Dart have an easy Gherkin integration?

Yes: [`bdd_widget_test`](https://pub.dev/packages/bdd_widget_test) is the one to try. It turns
`.feature` files into ordinary `testWidgets` tests, so `flutter test` still runs them.

Package pages read on 2026-11-30. Nothing has been tried in Ops.

## Why it could suit Ops

- **Maintained**: version 3.1.0 came out in mid-November 2026, and Windows is listed as supported.
- **Should work with our versions**: it needs Dart 3.11 or newer and works with Flutter 3.50 and up.
  Ops requires Dart 3.13.7 or newer, and its notes say it uses Flutter 3.50. Since 3.0.4, the
  package can also use `material_ui` imports, as Ops does.
- **Integration tests**: Ops already includes `integration_test`. What to add:
  - `bdd_widget_test` and `build_runner` in `dev_dependencies`
  - a new `build.yaml` that lists the test folders
  - the `.feature` files, in `integration_test/`
- **Most of Gherkin**: it supports `Background`, `Scenario Outline` with examples, `Rule`, tags, data
  tables and optional hooks. Multi-line text blocks (`"""`) are ignored.

## Setup

`pubspec.yaml`:

```yaml
dev_dependencies:
  build_runner:
  bdd_widget_test: ^3.1.0
```

`build.yaml`, for `.feature` files in `integration_test/`:

```yaml
targets:
  $default:
    sources:
      - integration_test/**
      - test/**
      - lib/**
      - $package$
```

Generate the tests, and keep generating them when a `.feature` file changes:

```
dart run build_runner watch --delete-conflicting-outputs
```

Then run them with `flutter test`; integration tests on Windows need `-d windows`.

## Example

What a test for task 3.7 of `ops-history-graph` (the columns dropdown) might look like:

```gherkin
Feature: History columns

  Scenario: Hide the author column
    Given History is open on the sample repository
    When I turn off the {'Author'} column
    Then I don't see {'Mira'} text
```

The last line uses a built-in step. For each custom step, the package creates a Dart file to fill in
once and reuse. It doesn't overwrite those files, but the generated tests should not be edited.

## The catches

- **More to maintain**: `build_runner` has to run after a change to a `.feature` file. The values
  inside `{}` are Dart code, so it isn't quite plain Gherkin.
- **Same testing limits**: it doesn't make tests more reliable, and `integration_test` still can't
  control native Windows dialogs. Tests that open the app still need a desktop session.

## Other options

- [`flutter_gherkin`](https://pub.dev/packages/flutter_gherkin): not recommended
  - it reads the `.feature` files when the tests run, like Cucumber
  - its last stable release (2.0.0) is 5 years old and uses the older `flutter_driver`
  - version 3 never got past a release candidate, and the last one is 4 years old
- [`gherkin`](https://pub.dev/packages/gherkin): the Dart package `flutter_gherkin` is built on. It
  hasn't been updated in 4 years and has no built-in steps.
- [`bdd_framework`](https://fluttergems.dev/testing/): works the other way round. The tests are
  written in Dart and exported as `.feature` files. Only seen in search results; whether it is
  maintained hasn't been checked.

## Where Gherkin makes sense

- It fits a few user-level scenarios that the user wants to read or write. Unit and widget tests are
  better kept in plain Dart.
- It could suit the cube's acceptance checks (the `auto-merge` proposal): the user approves the
  scenarios, and agents write the steps.
- The steps then need protecting or reviewing too, because an agent could make a scenario pass by
  weakening the code behind it.

## Sources

- [`bdd_widget_test`](https://pub.dev/packages/bdd_widget_test) and its
  [changelog](https://pub.dev/packages/bdd_widget_test/changelog)
- [`flutter_gherkin`](https://pub.dev/packages/flutter_gherkin) and its
  [versions](https://pub.dev/packages/flutter_gherkin/versions)
- [`gherkin`](https://pub.dev/packages/gherkin)
- [Flutter Gems: testing](https://fluttergems.dev/testing/) (search only)
- [Flutter integration testing](https://docs.flutter.dev/cookbook/testing/integration/introduction.html)
  (search only)
