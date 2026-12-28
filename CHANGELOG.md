## 1.0.0

- Added shared Dart and Flutter analysis presets based on `lints` and `flutter_lints`.
- Added `line_length`, which uses `formatter.page_width` and defaults to 120 columns.
- Added blank-line warnings before returns and around `if` statements and loops.
- Added `explicit_declaration_types` for variables and parameters, including callback parameters.
- Disabled the overlapping built-in rules `strict_top_level_inference` and `prefer_typing_uninitialized_variables` in both presets.
- Added `prefer_single_line_if` for short standalone `if` statements that fit the configured width. It leaves `else if` branches unchanged.
- Added `prefer_ternary_over_if_else` for branches that both return a value or assign to the same variable.
- Added editor quick fixes and file-wide fixes for both `if` style rules.
