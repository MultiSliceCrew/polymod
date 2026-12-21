package polymod.hscript;

/**
 * Turns script error messages into advice a modder can act on, with "did you mean" suggestions
 * from the names the game gives to scripts, and shows the lines of code around an error.
 *
 * ```haxe
 * var hint = ScriptErrorHints.hint('Unknown variable "Conducter".');
 * // "Conducter" is not defined. Did you mean "Conductor"?
 * ```
 */
class ScriptErrorHints
{
  /**
   * Whether hints are added to recorded errors.
   */
  public static var enabled:Bool = true;

  /**
   * Extra names to suggest, like global functions the game adds to every script.
   */
  public static var extraNames:Array<String> = [];

  /**
   * Hint for an error message, or `null` when there is nothing useful to add.
   */
  public static function hint(message:Null<String>):Null<String>
  {
    if (!enabled || message == null) return null;

    var unknownVariable = ~/Unknown variable "([A-Za-z0-9_]+)"/;
    if (unknownVariable.match(message))
    {
      var name = unknownVariable.matched(1);
      var close = suggest(name, knownNames());
      var text = '"$name" is not defined here.';
      if (close != null) return text + ' Did you mean "$close"?';
      if (name.charAt(0) == name.charAt(0).toUpperCase()) return text + ' If it is a class, import it at the top of the script.';
      return text + ' Declare it with var first, or check the spelling.';
    }

    var invalidModule = ~/Invalid module "([A-Za-z0-9_.]+)"/;
    if (invalidModule.match(message))
    {
      var name = invalidModule.matched(1);
      var close = suggest(name, knownClassPaths());
      if (close != null) return 'The class "$name" was not found. Did you mean "$close"?';
      return 'The class "$name" was not found. It may have been renamed, or the game does not include it.';
    }

    var blacklisted = ~/Blacklisted (module|field) "([A-Za-z0-9_.]+)"/;
    if (blacklisted.match(message))
    {
      return '"${blacklisted.matched(2)}" is blocked for mods, to keep players safe. Use the game\'s own helpers instead.';
    }

    var nullField = ~/Cannot reference field "([^"]+)" of a null object/;
    if (nullField.match(message))
    {
      var field = nullField.matched(1);
      return 'Something was null when reading ".$field". Check that it exists first, for example with "?.$field" or "if (x != null)".';
    }

    var invalidAccess = ~/Invalid access to field "([^"]+)"/;
    if (invalidAccess.match(message))
    {
      return 'That object has no field "${invalidAccess.matched(1)}". Check the spelling and the type of the object.';
    }

    var argCount = ~/expected (\d+).*given (\d+)|requires (\d+) .*but (\d+)/i;
    if (message.indexOf("argument") >= 0 && argCount.match(message))
    {
      return 'The function was called with the wrong number of arguments.';
    }

    var unexpected = ~/Unexpected token "?([^"]*)"?/;
    if (unexpected.match(message))
    {
      var token = unexpected.matched(1);
      if (token == "}" || token == ")" || token == "]") return 'Syntax error near "$token": a bracket is missing or there is one too many.';
      return 'Syntax error near "$token". A ";", ")" or "}" is probably missing just before it.';
    }

    if (message.indexOf("Unterminated string") >= 0) return 'A text is missing its closing quote.';
    if (message.indexOf("Unclosed") >= 0) return 'A bracket or comment is not closed.';

    var finalSet = ~/Cannot assign final field "([^"]+)"/;
    if (finalSet.match(message)) return '"${finalSet.matched(1)}" was declared with final and cannot change. Use var if it needs to change.';

    var iterator = ~/Invalid iterator "([^"]*)"/;
    if (iterator.match(message)) return 'Only arrays, maps, ranges like 0...10 and objects with iterator() can be used in a for loop.';

    var privateField = ~/Cannot access private field "([^"]+)"/;
    if (privateField.match(message)) return '"${privateField.matched(1)}" is private. Add @:privateAccess before the expression if the game allows it.';

    if (message.indexOf("should be declared with \"override\"") >= 0) return 'Add "override" before "function", since the parent class already has this function.';
    if (message.indexOf("Stack overflow") >= 0 || message.indexOf("stack overflow") >= 0) return 'A function keeps calling itself forever.';
    if (message.indexOf("loop") >= 0 && message.indexOf("limit") >= 0) return 'A loop ran too long and was stopped. Check its exit condition.';

    return null;
  }

  /**
   * The name closest to `name` in `candidates`, or `null` when none is close enough.
   */
  public static function suggest(name:String, candidates:Iterable<String>):Null<String>
  {
    if (name == null || name.length == 0) return null;

    var lowerName = name.toLowerCase();
    var shortName = lowerName.split(".").pop();
    var best:Null<String> = null;
    var bestDistance = Math.max(2, Std.int(name.length / 3)) + 1;

    for (candidate in candidates)
    {
      if (candidate == null || candidate == name) continue;
      var lower = candidate.toLowerCase();
      if (lower == lowerName) return candidate;

      var distance = Math.min(distanceBetween(lowerName, lower), distanceBetween(shortName, lower.split(".").pop()) + 1);
      if (distance < bestDistance)
      {
        bestDistance = distance;
        best = candidate;
      }
    }

    return best;
  }

  /**
   * The lines around `line` with a marker on it, like a compiler shows them.
   * @param line Line number, starting at 1.
   * @param around How many lines to show before and after.
   */
  public static function codeFrame(source:Null<String>, line:Int, around:Int = 2):String
  {
    if (source == null || line < 1) return "";

    var lines = StringTools.replace(source, "\r\n", "\n").split("\n");
    if (line > lines.length) return "";

    var first = Std.int(Math.max(1, line - around));
    var last = Std.int(Math.min(lines.length, line + around));
    var width = Std.string(last).length;
    var buffer = new StringBuf();

    for (number in first...last + 1)
    {
      var label = StringTools.lpad(Std.string(number), " ", width);
      buffer.add(number == line ? "> " : "  ");
      buffer.add(label);
      buffer.add(" | ");
      buffer.add(lines[number - 1]);
      buffer.add("\n");
    }

    return buffer.toString();
  }

  /**
   * Edit distance between two texts.
   */
  public static function distanceBetween(a:String, b:String):Int
  {
    if (a == b) return 0;
    if (a.length == 0) return b.length;
    if (b.length == 0) return a.length;

    var previous = [for (i in 0...b.length + 1) i];
    var current = [for (i in 0...b.length + 1) 0];

    for (i in 1...a.length + 1)
    {
      current[0] = i;
      for (j in 1...b.length + 1)
      {
        var cost = a.charCodeAt(i - 1) == b.charCodeAt(j - 1) ? 0 : 1;
        var value = previous[j] + 1;
        if (current[j - 1] + 1 < value) value = current[j - 1] + 1;
        if (previous[j - 1] + cost < value) value = previous[j - 1] + cost;
        current[j] = value;
      }
      var swap = previous;
      previous = current;
      current = swap;
    }

    return previous[b.length];
  }

  @:noCompletion private static function knownNames():Array<String>
  {
    var result = extraNames.copy();
    #if !macro
    for (key in polymod.hscript._internal.PolymodScriptClass.defaultImports.keys())
      result.push(key.split(".").pop());
    for (key in polymod.hscript._internal.PolymodScriptClass.importOverrides.keys())
      result.push(key.split(".").pop());
    #end
    for (word in ["trace", "this", "super", "null", "true", "false", "Std", "Math", "StringTools", "Reflect", "Type", "Lambda"])
      result.push(word);
    return result;
  }

  @:noCompletion private static function knownClassPaths():Array<String>
  {
    var result:Array<String> = [];
    #if !macro
    for (key in polymod.hscript._internal.PolymodScriptClass.defaultImports.keys())
    {
      var cls = polymod.hscript._internal.PolymodScriptClass.defaultImports.get(key);
      result.push(cls != null ? Type.getClassName(cls) : key);
    }
    for (key in polymod.hscript._internal.PolymodScriptClass.importOverrides.keys())
      result.push(key);
    #end
    return result;
  }
}
