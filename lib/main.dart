import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analysis_server_plugin/edit/dart/dart_fix_kind_priority.dart';
import 'package:analysis_server_plugin/plugin.dart';
import 'package:analysis_server_plugin/registry.dart';
import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/analysis/analysis_context.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/precedence.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';
import 'package:analyzer/source/line_info.dart';
import 'package:analyzer/source/source_range.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';

final Plugin plugin = _NLinterPlugin();

class _NLinterPlugin extends Plugin {
  @override
  String get name => 'NLinter';

  @override
  void register(PluginRegistry registry) {
    registry.registerLintRule(_LineLength());
    registry.registerLintRule(_NewlineBeforeReturn());
    registry.registerLintRule(_NewlineAroundIf());
    _registerIfStyle(registry, _IfStyle.singleLine);
    _registerIfStyle(registry, _IfStyle.ternary);
    registry.registerLintRule(_NewlineAroundLoop());
    registry.registerLintRule(_ExplicitDeclarationTypes());
  }
}

class _LineLength extends AnalysisRule {
  static const LintCode _code = LintCode(
    'line_length',
    'This line exceeds {0} characters.',
    severity: DiagnosticSeverity.WARNING,
  );

  _LineLength() : super(name: _code.lowerCaseName, description: 'Limit the length of Dart source lines.');

  @override
  DiagnosticCode get diagnosticCode => _code;

  @override
  void registerNodeProcessors(RuleVisitorRegistry registry, RuleContext context) {
    registry.addCompilationUnit(this, _LineVisitor(this, context));
  }
}

class _LineVisitor extends SimpleAstVisitor<void> {
  static final RegExp _lines = RegExp(r'[^\r\n]+');

  final _LineLength rule;
  final RuleContext context;

  _LineVisitor(this.rule, this.context);

  @override
  void visitCompilationUnit(CompilationUnit node) {
    final RuleContextUnit unit = context.currentUnit!;
    final int limit = _pageWidth(unit);
    final String content = unit.content;

    for (final Match line in _lines.allMatches(content)) {
      if (line.end - line.start <= limit) continue;

      int overflowStart = line.start;
      final Iterable<int> characters = line[0]!.runes.take(limit);

      for (final int character in characters) {
        overflowStart += character > 0xFFFF ? 2 : 1;
      }

      if (overflowStart < line.end) rule.reportAtOffset(overflowStart, line.end - overflowStart, arguments: [limit]);
    }
  }
}

class _NewlineBeforeReturn extends AnalysisRule {
  static const LintCode _code = LintCode(
    'newline_before_return',
    'Add a blank line before this return statement.',
    severity: DiagnosticSeverity.WARNING,
  );

  _NewlineBeforeReturn()
    : super(name: _code.lowerCaseName, description: 'Separate a return from the preceding statement.');

  @override
  DiagnosticCode get diagnosticCode => _code;

  @override
  void registerNodeProcessors(RuleVisitorRegistry registry, RuleContext context) {
    registry.addBlock(this, _ReturnVisitor(this, context));
  }
}

class _ReturnVisitor extends SimpleAstVisitor<void> {
  final _NewlineBeforeReturn rule;
  final RuleContext context;

  _ReturnVisitor(this.rule, this.context);

  @override
  void visitBlock(Block node) {
    final String content = context.currentUnit!.content;
    final NodeList<Statement> statements = node.statements;

    for (int index = 1; index < statements.length; index++) {
      final Statement statement = statements[index];

      if (statement is! ReturnStatement) continue;

      final Statement previous = statements[index - 1];

      if (!_hasBlankLineBetween(content, previous, statement)) rule.reportAtToken(statement.returnKeyword);
    }
  }
}

class _NewlineAroundIf extends AnalysisRule {
  static const LintCode _code = LintCode(
    'newline_around_if',
    'Add a blank line {0} this if statement.',
    severity: DiagnosticSeverity.WARNING,
  );

  _NewlineAroundIf()
    : super(name: _code.lowerCaseName, description: 'Separate if statements from neighboring statements.');

  @override
  DiagnosticCode get diagnosticCode => _code;

  @override
  void registerNodeProcessors(RuleVisitorRegistry registry, RuleContext context) {
    _registerStatementSpacing(registry, context, this, _SpacedStatement.ifStatement);
  }
}

class _NewlineAroundLoop extends AnalysisRule {
  static const LintCode _code = LintCode(
    'newline_around_loop',
    'Add a blank line {0} this loop.',
    severity: DiagnosticSeverity.WARNING,
  );

  _NewlineAroundLoop() : super(name: _code.lowerCaseName, description: 'Separate loops from neighboring statements.');

  @override
  DiagnosticCode get diagnosticCode => _code;

  @override
  void registerNodeProcessors(RuleVisitorRegistry registry, RuleContext context) {
    _registerStatementSpacing(registry, context, this, _SpacedStatement.loop);
  }
}

enum _SpacedStatement {
  ifStatement,
  loop;

  static _SpacedStatement? of(Statement statement) => switch (statement) {
    IfStatement() => ifStatement,
    ForStatement() || WhileStatement() || DoStatement() => loop,
    _ => null,
  };
}

void _registerStatementSpacing(
  RuleVisitorRegistry registry,
  RuleContext context,
  AnalysisRule rule,
  _SpacedStatement kind,
) {
  final _StatementSpacingVisitor visitor = _StatementSpacingVisitor(rule, context, kind);
  registry.addBlock(rule, visitor);
  registry.addSwitchStatement(rule, visitor);
}

class _StatementSpacingVisitor extends SimpleAstVisitor<void> {
  final AnalysisRule rule;
  final RuleContext context;
  final _SpacedStatement kind;

  _StatementSpacingVisitor(this.rule, this.context, this.kind);

  @override
  void visitBlock(Block node) {
    _checkStatements(node.statements, returnsCheckedSeparately: true);
  }

  @override
  void visitSwitchStatement(SwitchStatement node) {
    for (final SwitchMember member in node.members) {
      _checkStatements(member.statements, returnsCheckedSeparately: false);
    }
  }

  void _checkStatements(NodeList<Statement> statements, {required bool returnsCheckedSeparately}) {
    final String content = context.currentUnit!.content;

    for (int index = 1; index < statements.length; index++) {
      final Statement previous = statements[index - 1];
      final Statement current = statements[index];
      final _SpacedStatement? currentKind = _SpacedStatement.of(current);
      final bool before = currentKind == kind;
      final bool after = currentKind == null && _SpacedStatement.of(previous) == kind;

      if (!before && !after) continue;

      if (returnsCheckedSeparately && current is ReturnStatement) continue;

      if (_hasBlankLineBetween(content, previous, current)) continue;

      final Token token = before ? current.beginToken : previous.endToken;
      rule.reportAtToken(token, arguments: [before ? 'before' : 'after']);
    }
  }
}

final RegExp _lineBreak = RegExp(r'\r\n|[\r\n]');

bool _hasBlankLineBetween(String content, Statement previous, Statement current) {
  final List<String> lines = content.substring(previous.end, current.offset).split(_lineBreak);

  return lines.length > 2 && lines.getRange(1, lines.length - 1).any((String line) => line.trim().isEmpty);
}

class _ExplicitDeclarationTypes extends AnalysisRule {
  static const LintCode _code = LintCode(
    'explicit_declaration_types',
    'Declare an explicit type for {0}.',
    severity: DiagnosticSeverity.WARNING,
  );

  _ExplicitDeclarationTypes()
    : super(name: _code.lowerCaseName, description: 'Declare the types of variables and parameters explicitly.');

  @override
  DiagnosticCode get diagnosticCode => _code;

  @override
  void registerNodeProcessors(RuleVisitorRegistry registry, RuleContext context) {
    final _DeclarationTypesVisitor visitor = _DeclarationTypesVisitor(this);
    registry.addVariableDeclarationList(this, visitor);
    registry.addDeclaredIdentifier(this, visitor);
    registry.addDeclaredVariablePattern(this, visitor);
    registry.addSimpleFormalParameter(this, visitor);
  }
}

class _DeclarationTypesVisitor extends SimpleAstVisitor<void> {
  final _ExplicitDeclarationTypes rule;

  _DeclarationTypesVisitor(this.rule);

  @override
  void visitVariableDeclarationList(VariableDeclarationList node) {
    if (node.type != null) return;

    for (final VariableDeclaration variable in node.variables) {
      _report(variable.name);
    }
  }

  @override
  void visitDeclaredIdentifier(DeclaredIdentifier node) {
    if (node.type == null) _report(node.name);
  }

  @override
  void visitDeclaredVariablePattern(DeclaredVariablePattern node) {
    if (node.type == null) _report(node.name);
  }

  @override
  void visitSimpleFormalParameter(SimpleFormalParameter node) {
    final Token? name = node.name;

    if (node.type == null && name != null) _report(name);
  }

  void _report(Token name) {
    if (!name.isSynthetic) rule.reportAtToken(name, arguments: [name.lexeme]);
  }
}

int _pageWidth(RuleContextUnit unit) {
  final AnalysisContext? context = unit.unit.declaredFragment?.element.session.analysisContext;

  return context?.getAnalysisOptionsForFile(unit.file).formatterOptions.pageWidth ?? 120;
}

Statement? _singleStatement(Statement statement) {
  if (statement is! Block) return statement;

  return statement.statements.length == 1 ? statement.statements.single : null;
}

enum _IfStyle {
  singleLine(
    LintCode('prefer_single_line_if', 'Write this if statement on one line.', severity: DiagnosticSeverity.WARNING),
    FixKind('nlinter.singleLineIf', DartFixKindPriority.standard, 'Write if on one line'),
    FixKind('nlinter.singleLineIf.file', DartFixKindPriority.inFile, 'Collapse all short if statements in file'),
  ),
  ternary(
    LintCode(
      'prefer_ternary_over_if_else',
      'Use a conditional expression for these two branches.',
      severity: DiagnosticSeverity.WARNING,
    ),
    FixKind('nlinter.useTernary', DartFixKindPriority.standard, 'Replace if/else with a conditional expression'),
    FixKind('nlinter.useTernary.file', DartFixKindPriority.inFile, 'Replace all eligible if/else statements in file'),
  );

  final LintCode code;
  final FixKind fix;
  final FixKind fixInFile;

  const _IfStyle(this.code, this.fix, this.fixInFile);
}

void _registerIfStyle(PluginRegistry registry, _IfStyle style) {
  registry.registerLintRule(_IfStyleRule(style));
  registry.registerFixForRule(
    style.code,
    ({required CorrectionProducerContext context}) => _IfStyleFix(style, context: context),
  );
  registry.registerFixForRule(
    style.code,
    ({required CorrectionProducerContext context}) => _IfStyleFix(style, context: context, wholeFile: true),
  );
}

class _IfStyleRule extends AnalysisRule {
  final _IfStyle style;

  _IfStyleRule(this.style) : super(name: style.code.lowerCaseName, description: style.code.problemMessage);

  @override
  DiagnosticCode get diagnosticCode => style.code;

  @override
  void registerNodeProcessors(RuleVisitorRegistry registry, RuleContext context) {
    registry.addIfStatement(this, _IfStyleVisitor(this, context));
  }
}

class _IfStyleVisitor extends SimpleAstVisitor<void> {
  final _IfStyleRule rule;
  final RuleContext context;

  _IfStyleVisitor(this.rule, this.context);

  @override
  void visitIfStatement(IfStatement node) {
    final RuleContextUnit unit = context.currentUnit!;
    final _IfRewrites rewrites = _IfRewrites(unit.content, unit.unit.lineInfo, _pageWidth(unit));

    if (rewrites.replacement(rule.style, node) != null) rule.reportAtToken(node.ifKeyword);
  }
}

class _IfStyleFix extends ResolvedCorrectionProducer {
  final _IfStyle style;
  final bool wholeFile;

  _IfStyleFix(this.style, {required super.context, this.wholeFile = false});

  @override
  CorrectionApplicability get applicability => CorrectionApplicability.singleLocation;

  @override
  FixKind get fixKind => wholeFile ? style.fixInFile : style.fix;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final AstNode? target = coveringNode;

    if (target is! IfStatement) return;

    final _IfRewrites rewrites = _IfRewrites(
      unitResult.content,
      unitResult.lineInfo,
      analysisOptions.formatterOptions.pageWidth ?? 120,
    );
    final String? replacement = rewrites.replacement(style, target);

    if (replacement == null) return;

    final List<({IfStatement node, String text})> replacements;

    if (wholeFile) {
      final _IfFileVisitor visitor = _IfFileVisitor(style, rewrites);
      unit.accept(visitor);
      replacements = visitor.replacements;

      if (replacements.length < 2) return;
    } else {
      replacements = [(node: target, text: replacement)];
    }

    await builder.addGenericFileEdit(file, (FileEditBuilder edit) {
      for (final ({IfStatement node, String text}) replacement in replacements) {
        final IfStatement node = replacement.node;
        edit.addSimpleReplacement(SourceRange(node.offset, node.length), replacement.text);
      }
    });
  }
}

class _IfFileVisitor extends RecursiveAstVisitor<void> {
  static final RegExp _ignoreDirective = RegExp(r'^//[ \t]*ignore(_for_file)?:[ \t]*(.*)$');

  final _IfStyle style;
  final _IfRewrites rewrites;
  final List<({IfStatement node, String text})> replacements = [];
  final Set<int> _ignoredLines = {};

  _IfFileVisitor(this.style, this.rewrites);

  @override
  void visitCompilationUnit(CompilationUnit node) {
    final RegExp ignoreCode = RegExp(
      '(?:^|,)\\s*(?:nlinter/${style.code.lowerCaseName}|type\\s*=\\s*lint)(?=\\s|,|\$)',
      caseSensitive: false,
    );

    for (Token? token = node.beginToken; token != null; token = token.next) {
      for (Token? comment = token.precedingComments; comment != null; comment = comment.next) {
        final RegExpMatch? directive = _ignoreDirective.firstMatch(comment.lexeme);

        if (directive == null || !ignoreCode.hasMatch(directive[2]!)) continue;

        if (directive[1] != null) return;

        final CharacterLocation location = rewrites.lineInfo.getLocation(comment.offset);
        final int lineStart = rewrites.lineInfo.getOffsetOfLine(location.lineNumber - 1);
        final bool standalone = rewrites.content.substring(lineStart, comment.offset).trim().isEmpty;
        _ignoredLines.add(location.lineNumber + (standalone ? 1 : 0));
      }

      if (token.type == TokenType.EOF) break;
    }

    super.visitCompilationUnit(node);
  }

  @override
  void visitIfStatement(IfStatement node) {
    final int line = rewrites.lineInfo.getLocation(node.offset).lineNumber;

    if (!_ignoredLines.contains(line)) {
      final String? text = rewrites.replacement(style, node);

      if (text != null) {
        replacements.add((node: node, text: text));

        return;
      }
    }

    super.visitIfStatement(node);
  }
}

class _IfRewrites {
  static const Set<String> _noSpaceAfter = {'(', '[', '.', '?.', '..', '?..'};
  static const Set<String> _noSpaceBefore = {')', ']', ',', ';', '.', '?.', '..', '?..'};

  final String content;
  final LineInfo lineInfo;
  final int limit;

  _IfRewrites(this.content, this.lineInfo, this.limit);

  String? replacement(_IfStyle style, IfStatement node) => switch (style) {
    _IfStyle.singleLine => _singleLine(node),
    _IfStyle.ternary => _ternary(node),
  };

  String? _singleLine(IfStatement node) {
    final AstNode? parent = node.parent;

    if (node.elseStatement != null || (parent is IfStatement && parent.elseStatement == node)) return null;

    final Statement? statement = _singleStatement(node.thenStatement);

    if (statement == null) return null;

    if (statement is! ExpressionStatement &&
        statement is! ReturnStatement &&
        statement is! BreakStatement &&
        statement is! ContinueStatement &&
        statement is! YieldStatement &&
        statement is! AssertStatement) {
      return null;
    }

    if (node.thenStatement is! Block && lineInfo.lineNumberDifference(node.offset, node.end) == 0) return null;

    final String before = content.substring(node.rightParenthesis.end, statement.offset);
    final String after = content.substring(statement.end, node.end);

    if (before.replaceAll('{', '').trim().isNotEmpty || after.replaceAll('}', '').trim().isNotEmpty) return null;

    final String? condition = _oneLine(node.ifKeyword, node.rightParenthesis);
    final String? body = _oneLine(statement.beginToken, statement.endToken);

    if (condition == null || body == null) return null;

    final String replacement = '$condition $body';

    return _fits(node, replacement) ? replacement : null;
  }

  String? _oneLine(Token first, Token last) {
    final StringBuffer text = StringBuffer();
    Token? previous;

    for (Token? token = first; token != null; token = token.next) {
      if (token.isSynthetic || _lineBreak.hasMatch(token.lexeme)) return null;

      if (previous != null) {
        if (token.precedingComments != null) return null;

        final String gap = content.substring(previous.end, token.offset);
        final bool joinsDirectly = _noSpaceAfter.contains(previous.lexeme) || _noSpaceBefore.contains(token.lexeme);
        final String separator = joinsDirectly ? '' : ' ';
        text.write(_lineBreak.hasMatch(gap) ? separator : gap);
      }

      text.write(token.lexeme);

      if (token == last) return text.toString();

      previous = token;
    }

    return null;
  }

  String? _ternary(IfStatement node) {
    final Statement? alternative = node.elseStatement;

    if (alternative == null || node.caseClause != null || _hasInteriorComment(node)) return null;

    final Statement? whenTrue = _singleStatement(node.thenStatement);
    final Statement? whenFalse = _singleStatement(alternative);

    if (whenTrue is ReturnStatement && whenFalse is ReturnStatement) {
      final Expression? trueValue = whenTrue.expression;
      final Expression? falseValue = whenFalse.expression;

      if (trueValue == null || falseValue == null) return null;

      return _conditional(node, 'return', trueValue, falseValue);
    }

    final AssignmentExpression? trueAssignment = _simpleAssignment(whenTrue);
    final AssignmentExpression? falseAssignment = _simpleAssignment(whenFalse);

    if (trueAssignment == null ||
        falseAssignment == null ||
        trueAssignment.writeElement == null ||
        trueAssignment.writeElement != falseAssignment.writeElement) {
      return null;
    }

    final Expression target = trueAssignment.leftHandSide;

    return _conditional(node, '${_source(target)} =', trueAssignment.rightHandSide, falseAssignment.rightHandSide);
  }

  AssignmentExpression? _simpleAssignment(Statement? statement) {
    if (statement case ExpressionStatement(
      expression: final AssignmentExpression assignment,
    ) when assignment.operator.type == TokenType.EQ && assignment.leftHandSide is SimpleIdentifier) {
      return assignment;
    }

    return null;
  }

  bool _hasInteriorComment(IfStatement node) {
    for (Token? token = node.ifKeyword.next; token != null && token.offset < node.end; token = token.next) {
      if (token.isSynthetic || token.precedingComments != null) return true;
    }

    return false;
  }

  String _conditional(IfStatement node, String keyword, Expression whenTrue, Expression whenFalse) {
    final String condition = _operand(node.expression);
    final String trueValue = _operand(whenTrue);
    final String falseValue = _operand(whenFalse);
    final String singleLine = '$keyword $condition ? $trueValue : $falseValue;';

    if (!_lineBreak.hasMatch(singleLine) && _fits(node, singleLine)) return singleLine;

    final String newline = _lineBreak.firstMatch(content)?.group(0) ?? '\n';
    final String indentation = ' ' * (_column(node.offset) + 4);

    return '$keyword $condition$newline$indentation? $trueValue$newline$indentation: $falseValue;';
  }

  String _operand(Expression expression) {
    final String source = _source(expression);

    return expression.precedence <= Precedence.conditional ? '($source)' : source;
  }

  String _source(AstNode node) => content.substring(node.offset, node.end);

  int _column(int offset) {
    final CharacterLocation location = lineInfo.getLocation(offset);
    final int start = lineInfo.getOffsetOfLine(location.lineNumber - 1);

    return content.substring(start, offset).runes.length;
  }

  bool _fits(IfStatement node, String text) {
    final int lineEnd = content.indexOf(_lineBreak, node.end);
    final String suffix = content.substring(node.end, lineEnd < 0 ? content.length : lineEnd).trimRight();

    return _column(node.offset) + text.runes.length + suffix.runes.length <= limit;
  }
}
