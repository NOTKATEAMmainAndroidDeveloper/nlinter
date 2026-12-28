# nlinter

Shared Dart and Flutter analysis presets with custom rules for types, spacing, and control flow.

## Requirements

Dart 3.11 or later within the Dart 3.x series. Flutter projects need a Flutter SDK that bundles a compatible Dart version.

## Setup

For a hosted release, add the package as a development dependency.

```sh
dart pub add --dev nlinter
```

In a Flutter project, use `flutter pub add --dev nlinter`.

Add the preset and plugin to the project's root `analysis_options.yaml`.

```yaml
include: package:nlinter/dart.yaml

plugins:
  nlinter:
    version: ^1.0.0
```

Use `include: package:nlinter/flutter.yaml` for Flutter. The Dart preset builds on `lints/recommended.yaml`,
and the Flutter preset adds `flutter_lints/flutter.yaml`. The top-level `plugins` entry loads the custom rules.

### Local checkout

In `pubspec.yaml`, point the development dependency to the checkout.

```yaml
dev_dependencies:
  nlinter:
    path: ../nlinter
```

Use the same path for the plugin in `analysis_options.yaml`.

```yaml
include: package:nlinter/flutter.yaml

plugins:
  nlinter:
    path: ../nlinter
```

Replace `../nlinter` with the path from your project to the checkout. Run `dart pub get`
or `flutter pub get` after changing the dependency. If the editor already has an analysis
session open, restart the Dart Analysis Server after changing the plugin configuration.

## Rules

Both presets enable these diagnostics as warnings.

| Rule | What it checks |
| --- | --- |
| `line_length` | Dart lines that exceed `formatter.page_width`. |
| `newline_before_return` | A missing blank line before a `return` that follows another statement in the same block. |
| `newline_around_if` | A missing blank line between an `if` chain and an adjacent statement. |
| `newline_around_loop` | A missing blank line between a loop and an adjacent statement. Covers `for`, `for-in`, `while`, and `do while`. |
| `prefer_single_line_if` | A short `if` with one simple statement that fits on one line. Applies to standalone `if` statements without an `else` branch. |
| `prefer_ternary_over_if_else` | An `if/else` whose branches both return a value or both assign a value to the same variable. |
| `explicit_declaration_types` | Missing explicit types on variables and parameters, including callback parameters. Constructor forwarding parameters such as `this.field` and `super.parameter` retain their shorthand. |

The default line width is 120 columns. Override it to change the formatter width and the thresholds used by
`line_length` and `prefer_single_line_if`.

```yaml
formatter:
  page_width: 140
```

To disable a custom diagnostic, add `diagnostics` to the plugin's entry.

```yaml
plugins:
  nlinter:
    version: ^1.0.0
    diagnostics:
      explicit_declaration_types: false
```

Override built-in lints under `linter.rules`. When a `return` immediately follows an `if` or a loop
in the same block, `newline_before_return` owns that spacing check.

Run `dart analyze` or `flutter analyze` to check the project.
