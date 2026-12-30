package polymod.hscript;

import polymod.hscript._internal.Expr;
import polymod.hscript._internal.Parser;
import polymod.hscript._internal.Tools;

typedef ScriptLintIssue =
{
  var line:Int;
  var severity:ScriptLintSeverity;
  var message:String;
  var ?hint:String;
}

enum abstract ScriptLintSeverity(String) to String
{
  var ERROR = 'error';
  var WARNING = 'warning';
}

private class LintLocal
{
  public var name:String;
  public var line:Int;
  public var isFinal:Bool;
  public var reads:Int = 0;
  public var kind:String;

  public function new(name:String, line:Int, isFinal:Bool, kind:String)
  {
    this.name = name;
    this.line = line;
    this.isFinal = isFinal;
    this.kind = kind;
  }
}

/**
 * Finds likely mistakes in scripts without running them, for mod authors and editors:
 * names that do not exist (with "did you mean"), unused local variables and imports, code after
 * `return`, `break` outside loops, writes to `final` locals, `=` used as a condition, `x = x`,
 * `a == a` and parameters with the same name.
 *
 * Names a script gets from outside (set with `Interp.variables` or `extraNames`) are not known to it,
 * so pass them in `known`. Inside a class that extends a class the linter cannot find, unknown names
 * are not reported, because they may be inherited fields.
 */
class ScriptLinter
{
  /**
   * Names every script can use, added to the ones Polymod knows (default imports, `ScriptErrorHints.extraNames`).
   */
  public static var globalNames:Array<String> = [];

  static final BUILTINS:Array<String> = [
    'trace', 'this', 'super', 'null', 'true', 'false', 'Std', 'Math', 'StringTools', 'Reflect', 'Type', 'Lambda', 'Array', 'Bool', 'Dynamic',
    'Float', 'Int', 'String', 'Map', 'Date', 'DateTools', 'EReg', 'Xml', 'haxe', 'Sys', 'Void', 'Class', 'Enum', 'Any', 'Null', 'StringBuf',
    'IntIterator', 'Iterator', 'Iterable', 'UInt', 'Single', 'Int64', 'Json', 'Unserializer', 'Serializer', '_', 'arguments'
  ];

  var issues:Array<ScriptLintIssue> = [];
  var scopes:Array<Map<String, LintLocal>> = [];
  var known:Map<String, Bool> = [];
  var imports:Map<String, {line:Int, used:Bool}> = [];
  var checkUnknown:Bool = true;
  var loopDepth:Int = 0;
  var lastLine:Int = 0;

  /**
   * Lints a scripted class file (`.hxc`): every class, enum and function in it.
   */
  public static function lintModule(source:String, origin:String = 'script', ?known:Array<String>):Array<ScriptLintIssue>
  {
    final linter:ScriptLinter = new ScriptLinter(known);
    final decls:Array<ModuleDecl> = try new Parser().parseModule(source, origin) catch (e:Dynamic) return [parseIssue(e)];
    linter.module(decls);
    return linter.finish();
  }

  /**
   * Lints a plain script (expressions, like the ones `ScriptRunner` runs).
   */
  public static function lintScript(source:String, origin:String = 'script', ?known:Array<String>):Array<ScriptLintIssue>
  {
    final linter:ScriptLinter = new ScriptLinter(known);
    final parser:Parser = new Parser();
    parser.allowTypes = true;
    parser.allowJSON = true;
    parser.allowMetadata = true;
    final program:Expr = try parser.parseString(source, origin) catch (e:Dynamic) return [parseIssue(e)];
    linter.pushScope();
    linter.hoist([program]);
    linter.walk(program);
    linter.popScope(false);
    return linter.finish();
  }

  /**
   * Formats issues as `origin:line: severity: message (hint)` lines.
   */
  public static function describe(issues:Array<ScriptLintIssue>, origin:String):String
  {
    return [
      for (issue in issues)
        '$origin:${issue.line}: ${issue.severity}: ${issue.message}' + (issue.hint != null ? ' (${issue.hint})' : '')
    ].join('\n');
  }

  static function parseIssue(e:Dynamic):ScriptLintIssue
  {
    var line:Int = 0;
    #if hscriptPos
    if (Std.isOfType(e, Error)) line = (cast e : Error).line;
    #end
    return {line: line, severity: ERROR, message: Std.string(e)};
  }

  function new(?extra:Array<String>)
  {
    for (name in BUILTINS)
      known.set(name, true);
    for (name in globalNames)
      known.set(name, true);
    for (name in ScriptErrorHints.extraNames)
      known.set(name, true);
    #if !macro
    for (key in polymod.hscript._internal.PolymodScriptClass.defaultImports.keys())
      known.set(key.split('.').pop(), true);
    for (key in polymod.hscript._internal.PolymodScriptClass.importOverrides.keys())
      known.set(key.split('.').pop(), true);
    for (path in polymod.hscript._internal.PolymodScriptClass.listScriptClasses())
      known.set(path.split('.').pop(), true);
    #end
    if (extra != null)
      for (name in extra)
        known.set(name, true);
  }

  function finish():Array<ScriptLintIssue>
  {
    for (name => entry in imports)
      if (!entry.used) warn(entry.line, 'the import "$name" is never used');
    issues.sort((a, b) -> a.line != b.line ? a.line - b.line : (a.message < b.message ? -1 : 1));
    return issues;
  }

  function warn(line:Int, message:String, ?hint:String):Void
  {
    issues.push({line: line, severity: WARNING, message: message, hint: hint});
  }

  function error(line:Int, message:String, ?hint:String):Void
  {
    issues.push({line: line, severity: ERROR, message: message, hint: hint});
  }

  inline function lineOf(e:Expr):Int
  {
    #if hscriptPos
    lastLine = e.line;
    #end
    return lastLine;
  }

  function module(decls:Array<ModuleDecl>):Void
  {
    for (decl in decls)
      switch (decl)
      {
        case DImport(path, everything, alias):
          if (everything != true)
          {
            final name:String = alias ?? path[path.length - 1];
            known.set(name, true);
            // The functions and variables of the file itself are imported from the class that holds them.
            imports.set(name, {line: 0, used: path.length > 1 && StringTools.endsWith(path[path.length - 2], '_Fields_')});
          }
          else
            checkUnknown = false;
        case DUsing(path):
          known.set(path[path.length - 1], true);
        case DClass(c):
          known.set(c.name, true);
        case DEnum(e):
          known.set(e.name, true);
          for (field in e.fields)
            known.set(field.name, true);
        case DTypedef(t):
          known.set(t.name, true);
        case DInterface(i):
          known.set(i.name, true);
        default:
      }
    for (decl in decls)
      switch (decl)
      {
        case DClass(c):
          lintClass(c);
        default:
      }
  }

  function lintClass(c:ClassDecl):Void
  {
    final saved:Bool = checkUnknown;
    pushScope();
    final fields:Map<String, Bool> = [];
    for (field in c.fields.concat(c.staticFields))
    {
      if (fields.exists(field.name)) error(0, 'the field "${field.name}" is declared twice in ${c.name}');
      fields.set(field.name, true);
      declare(field.name, 0, false, 'field');
    }
    if (c.extend != null)
    {
      markType(c.extend);
      if (!addParentFields(c.extend)) checkUnknown = false;
    }
    for (type in c.implement)
      markType(type);
    for (field in c.fields.concat(c.staticFields))
      switch (field.kind)
      {
        case KVar(v):
          if (v.type != null) markType(v.type);
          if (v.expr != null) walk(v.expr);
        case KFunction(f):
          lintFunction(f.args, f.expr, f.ret);
      }
    popScope(false);
    checkUnknown = saved;
  }

  function addParentFields(type:CType):Bool
  {
    #if !macro
    final name:Null<String> = switch (type)
    {
      case CTPath(path, _): path.join('.');
      default: null;
    }
    if (name == null) return false;
    var cls:Null<Class<Dynamic>> = Type.resolveClass(polymod.hscript._internal.PolymodScriptClass.redirectPath(name));
    if (cls == null)
    {
      final short:String = name.split('.').pop();
      for (key => value in polymod.hscript._internal.PolymodScriptClass.defaultImports)
        if (key == name || key.split('.').pop() == short) cls = value;
    }
    if (cls == null) return false;
    var current:Null<Class<Dynamic>> = cls;
    while (current != null)
    {
      for (field in Type.getInstanceFields(current))
        known.set(field, true);
      for (field in Type.getClassFields(current))
        known.set(field, true);
      current = Type.getSuperClass(current);
    }
    return true;
    #else
    return false;
    #end
  }

  function lintFunction(args:Array<Argument>, body:Expr, ret:Null<CType>):Void
  {
    pushScope();
    final seen:Map<String, Bool> = [];
    for (arg in args)
    {
      if (seen.exists(arg.name)) error(lineOf(body), 'the parameter "${arg.name}" appears twice');
      seen.set(arg.name, true);
      if (arg.t != null) markType(arg.t);
      if (arg.value != null) walk(arg.value);
      declare(arg.name, lineOf(body), false, 'parameter');
    }
    if (ret != null) markType(ret);
    final loops:Int = loopDepth;
    loopDepth = 0;
    walk(body);
    loopDepth = loops;
    popScope(true);
  }

  function pushScope():Void
  {
    scopes.push([]);
  }

  function popScope(reportUnused:Bool):Void
  {
    final scope:Map<String, LintLocal> = scopes.pop();
    if (!reportUnused) return;
    for (local in scope)
      if (local.reads == 0 && local.kind == 'variable' && !StringTools.startsWith(local.name, '_'))
        warn(local.line, 'the variable "${local.name}" is never used');
  }

  function declare(name:String, line:Int, isFinal:Bool, kind:String):Void
  {
    if (scopes.length == 0) pushScope();
    scopes[scopes.length - 1].set(name, new LintLocal(name, line, isFinal, kind));
  }

  function lookup(name:String):Null<LintLocal>
  {
    var i:Int = scopes.length - 1;
    while (i >= 0)
    {
      final found:Null<LintLocal> = scopes[i].get(name);
      if (found != null) return found;
      i--;
    }
    return null;
  }

  function use(name:String, line:Int):Void
  {
    final local:Null<LintLocal> = lookup(name);
    if (local != null)
    {
      local.reads++;
      return;
    }
    final imported = imports.get(name);
    if (imported != null) imported.used = true;
    if (known.exists(name) || !checkUnknown) return;
    #if !macro
    if (Type.resolveClass(name) != null) return;
    #end
    final candidates:Array<String> = [for (key in known.keys()) key];
    for (scope in scopes)
      for (key in scope.keys())
        candidates.push(key);
    final suggestion:Null<String> = ScriptErrorHints.suggest(name, candidates);
    warn(line, '"$name" is not defined', suggestion != null ? 'did you mean "$suggestion"?' : null);
  }

  function markType(type:CType):Void
  {
    switch (type)
    {
      case CTPath(path, params):
        final imported = imports.get(path[path.length - 1]);
        if (imported != null) imported.used = true;
        if (path.length > 1)
        {
          final first = imports.get(path[0]);
          if (first != null) first.used = true;
        }
        if (params != null) for (param in params)
          markType(param);
      case CTFun(args, ret):
        for (arg in args)
          markType(arg);
        markType(ret);
      case CTAnon(fields):
        for (field in fields)
          markType(field.t);
      case CTParent(t), CTOpt(t), CTNamed(_, t):
        markType(t);
      case CTExpr(e):
        walk(e);
    }
  }

  function hoist(items:Array<Expr>):Void
  {
    for (item in items)
    {
      if (item == null) continue;
      switch (Tools.expr(item))
      {
        case EFunction(_, _, name, _) if (name != null):
          declare(name, lineOf(item), true, 'function');
        default:
      }
    }
  }

  function sameExpr(a:Expr, b:Expr):Bool
  {
    return switch [Tools.expr(a), Tools.expr(b)]
    {
      case [EIdent(x), EIdent(y)]: x == y;
      case [EField(t1, f1), EField(t2, f2)]: f1 == f2 && sameExpr(t1, t2);
      default: false;
    }
  }

  function condition(cond:Expr):Void
  {
    switch (Tools.expr(cond))
    {
      case EBinop('=', _, _):
        warn(lineOf(cond), 'an assignment is used as a condition', 'did you mean "=="?');
      case EParent(inner):
        switch (Tools.expr(inner))
        {
          case EBinop('=', _, _):
            warn(lineOf(cond), 'an assignment is used as a condition', 'did you mean "=="?');
          default:
        }
      default:
    }
    walk(cond);
  }

  function block(items:Array<Expr>):Void
  {
    pushScope();
    hoist(items);
    var ended:Bool = false;
    for (item in items)
    {
      if (item == null) continue;
      if (ended)
      {
        warn(lineOf(item), 'this code never runs');
        ended = false;
      }
      walk(item);
      switch (Tools.expr(item))
      {
        case EReturn(_), EThrow(_), EBreak, EContinue:
          ended = true;
        default:
      }
    }
    popScope(true);
  }

  function declarePattern(pattern:Expr):Void
  {
    switch (Tools.expr(pattern))
    {
      case EIdent(name):
        if (name == '_' || known.exists(name) || lookup(name) != null || name.charAt(0).toUpperCase() == name.charAt(0)) use(name, lineOf(pattern));
        else declare(name, lineOf(pattern), false, 'capture');
      case ECall(target, args):
        walk(target);
        for (arg in args)
          declarePattern(arg);
      case EArrayDecl(items):
        for (item in items)
          declarePattern(item);
      case EObject(fields):
        for (field in fields)
          declarePattern(field.e);
      case EBinop('=>', left, right):
        walk(left);
        declarePattern(right);
      case EBinop('=', name, right):
        declarePattern(name);
        declarePattern(right);
      case EParent(inner):
        declarePattern(inner);
      case EBinop('|', left, right):
        declarePattern(left);
        declarePattern(right);
      default:
        walk(pattern);
    }
  }

  function walk(e:Null<Expr>):Void
  {
    if (e == null) return;
    final line:Int = lineOf(e);
    switch (Tools.expr(e))
    {
      case EConst(_), EEReg(_, _):
      case EIdent(name):
        use(name, line);
      case EVar(name, type, value, _), EFinal(name, type, value, _):
        if (type != null) markType(type);
        walk(value);
        final isFinal:Bool = switch (Tools.expr(e)) { case EFinal(_): true; default: false; };
        if (isFinal && value == null) error(line, 'the final variable "$name" needs a value');
        declare(name, line, isFinal, 'variable');
      case EParent(inner):
        walk(inner);
      case EBlock(items):
        block(items);
      case EField(target, _):
        walk(target);
      case EBinop(op, left, right):
        if ((op == '==' || op == '!=' || op == '<' || op == '>' || op == '<=' || op == '>=') && sameExpr(left, right))
          warn(line, 'this compares a value with itself');
        if (op == '=' && sameExpr(left, right)) warn(line, 'this assigns a value to itself');
        if (op == '=' || (op.length > 1 && op.charAt(op.length - 1) == '=' && op != '==' && op != '!=' && op != '<=' && op != '>='))
        {
          switch (Tools.expr(left))
          {
            case EIdent(name):
              final local:Null<LintLocal> = lookup(name);
              if (local != null && local.isFinal && local.kind == 'variable') error(line, 'cannot assign to the final variable "$name"');
              if (local != null && op != '=') local.reads++;
              if (local == null) use(name, line);
            default:
              walk(left);
          }
          walk(right);
        }
        else
        {
          walk(left);
          walk(right);
        }
      case EUnop(_, _, target):
        walk(target);
      case ECall(target, args):
        walk(target);
        for (arg in args)
          walk(arg);
      case EIf(cond, then, otherwise):
        condition(cond);
        walk(then);
        walk(otherwise);
      case ETernary(cond, then, otherwise):
        condition(cond);
        walk(then);
        walk(otherwise);
      case EWhile(cond, body):
        condition(cond);
        loopDepth++;
        walk(body);
        loopDepth--;
      case EDoWhile(cond, body):
        loopDepth++;
        walk(body);
        loopDepth--;
        condition(cond);
      case EFor(name, iterable, body):
        walk(iterable);
        pushScope();
        declare(name, line, false, 'loop');
        loopDepth++;
        walk(body);
        loopDepth--;
        popScope(false);
      case EForGen(iterable, body):
        pushScope();
        Tools.getKeyIterator(iterable, (key, value, source) ->
        {
          walk(source);
          if (key != null) declare(key, line, false, 'loop');
          if (value != null) declare(value, line, false, 'loop');
          return null;
        });
        loopDepth++;
        walk(body);
        loopDepth--;
        popScope(false);
      case EBreak:
        if (loopDepth == 0) error(line, '"break" is not inside a loop');
      case EContinue:
        if (loopDepth == 0) error(line, '"continue" is not inside a loop');
      case ECast(target, type):
        if (type != null) markType(type);
        walk(target);
      case ECheckType(target, type):
        markType(type);
        walk(target);
      case EFunction(args, body, name, ret):
        if (name != null && lookup(name) == null) declare(name, line, true, 'function');
        lintFunction(args, body, ret);
      case EReturn(value):
        walk(value);
      case EArray(target, index):
        walk(target);
        walk(index);
      case EArrayDecl(items):
        for (item in items)
          walk(item);
      case EComprehension(inner, _):
        walk(inner);
      case ENew(cls, args):
        final short:String = cls.split('.').pop();
        final imported = imports.get(short);
        if (imported != null) imported.used = true;
        else if (checkUnknown && !known.exists(short) && !known.exists(cls) #if !macro && Type.resolveClass(polymod.hscript._internal.PolymodScriptClass.redirectPath(cls)) == null #end)
        {
          final suggestion:Null<String> = ScriptErrorHints.suggest(short, [for (key in known.keys()) key]);
          warn(line, 'the class "$cls" is not imported or does not exist', suggestion != null ? 'did you mean "$suggestion"?' : null);
        }
        for (arg in args)
          walk(arg);
      case EThrow(value):
        walk(value);
      case ETry(body, catches):
        walk(body);
        for (item in catches)
        {
          pushScope();
          if (item.t != null) markType(item.t);
          declare(item.name, line, false, 'catch');
          walk(item.e);
          popScope(false);
        }
      case EObject(fields):
        final keys:Map<String, Bool> = [];
        for (field in fields)
        {
          if (keys.exists(field.name)) warn(line, 'the key "${field.name}" appears twice in this object');
          keys.set(field.name, true);
          walk(field.e);
        }
      case ESwitch(subject, cases, fallback):
        walk(subject);
        for (item in cases)
        {
          pushScope();
          for (value in item.values)
            declarePattern(value);
          walk(item.guard);
          walk(item.expr);
          popScope(false);
        }
        walk(fallback);
      case EMeta(_, args, target):
        if (args != null) for (arg in args)
          walk(arg);
        walk(target);
    }
  }
}
