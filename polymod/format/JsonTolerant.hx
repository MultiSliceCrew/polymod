package polymod.format;

/**
 * Reads JSON written by hand: comments, trailing commas, a BOM, single quoted strings
 * and NaN or Infinity are accepted.
 */
class JsonTolerant
{
  public static function parse(text:String):Dynamic
  {
    if (text == null) return null;
    try
    {
      return haxe.Json.parse(text);
    }
    catch (_:Dynamic)
    {
      return haxe.Json.parse(clean(text));
    }
  }

  public static function tryParse(text:String):Null<Dynamic>
  {
    try
    {
      return parse(text);
    }
    catch (_:Dynamic)
    {
      return null;
    }
  }

  public static function isValid(text:String):Bool
  {
    try
    {
      parse(text);
      return true;
    }
    catch (_:Dynamic)
    {
      return false;
    }
  }

  public static function problem(text:Null<String>):Null<String>
  {
    if (text == null || StringTools.trim(text).length == 0) return 'the file is empty';
    final fixed:String = clean(text);
    var message:String;
    try
    {
      haxe.Json.parse(fixed);
      return null;
    }
    catch (e:Dynamic)
    {
      message = Std.string(e);
    }

    final position:EReg = ~/position (\d+)/;
    if (!position.match(message)) return message;
    final at:Int = Std.parseInt(position.matched(1)) ?? 0;
    final before:String = fixed.substr(0, at);
    final sameLines:Bool = fixed.split('\n').length == text.split('\n').length;
    final line:Int = before.split('\n').length;
    final column:Int = at - before.lastIndexOf('\n');
    final place:String = sameLines ? 'line $line, column $column' : 'near line $line';
    if (at >= fixed.length) return '$place: the file ends too early, a } or ] is missing';
    return '$place: unexpected "${fixed.charAt(at)}"';
  }

  public static function clean(text:String):String
  {
    if (text == null) return '';
    var input = text;
    if (input.length > 0 && input.charCodeAt(0) == 0xFEFF) input = input.substr(1);

    final out = new StringBuf();
    final length = input.length;
    var i = 0;
    var pendingComma = false;
    var pendingSpace = new StringBuf();

    inline function flushComma(next:Int)
    {
      if (pendingComma)
      {
        if (next != '}'.code && next != ']'.code) out.addChar(','.code);
        pendingComma = false;
        if (pendingSpace.length > 0)
        {
          out.add(pendingSpace.toString());
          pendingSpace = new StringBuf();
        }
      }
    }

    while (i < length)
    {
      final c = input.charCodeAt(i);

      if (c == '"'.code || c == "'".code)
      {
        flushComma(c);
        final quote = c;
        out.addChar('"'.code);
        i++;
        while (i < length)
        {
          final s = input.charCodeAt(i);
          if (s == '\\'.code && i + 1 < length)
          {
            final next = input.charCodeAt(i + 1);
            if (next == "'".code) out.addChar("'".code);
            else
            {
              out.addChar(s);
              out.addChar(next);
            }
            i += 2;
            continue;
          }
          if (s == quote)
          {
            i++;
            break;
          }
          if (s == '"'.code) out.add('\\"');
          else if (s == '\n'.code) out.add('\\n');
          else if (s == '\r'.code) out.add('\\r');
          else if (s == '\t'.code) out.add('\\t');
          else
            out.addChar(s);
          i++;
        }
        out.addChar('"'.code);
        continue;
      }

      if (c == '/'.code && i + 1 < length)
      {
        final next = input.charCodeAt(i + 1);
        if (next == '/'.code)
        {
          i += 2;
          while (i < length && input.charCodeAt(i) != '\n'.code)
            i++;
          continue;
        }
        if (next == '*'.code)
        {
          i += 2;
          while (i + 1 < length && !(input.charCodeAt(i) == '*'.code && input.charCodeAt(i + 1) == '/'.code))
          {
            if (input.charCodeAt(i) == '\n'.code) (pendingComma ? pendingSpace : out).addChar('\n'.code);
            i++;
          }
          i += 2;
          continue;
        }
      }

      if (c == ','.code)
      {
        if (pendingComma) out.addChar(','.code);
        pendingComma = true;
        i++;
        continue;
      }

      if (c == ' '.code || c == '\n'.code || c == '\r'.code || c == '\t'.code)
      {
        (pendingComma ? pendingSpace : out).addChar(c);
        i++;
        continue;
      }

      flushComma(c);

      if (startsWord(input, i, 'NaN'))
      {
        out.add('null');
        i += 3;
        continue;
      }
      if (startsWord(input, i, '-Infinity'))
      {
        out.add('-1e308');
        i += 9;
        continue;
      }
      if (startsWord(input, i, 'Infinity'))
      {
        out.add('1e308');
        i += 8;
        continue;
      }

      out.addChar(c);
      i++;
    }

    return out.toString();
  }

  static function startsWord(text:String, index:Int, word:String):Bool
  {
    if (text.substr(index, word.length) != word) return false;
    if (index > 0 && isWordChar(text.charCodeAt(index - 1))) return false;
    final end = index + word.length;
    return end >= text.length || !isWordChar(text.charCodeAt(end));
  }

  static inline function isWordChar(c:Int):Bool
  {
    return (c >= 'a'.code && c <= 'z'.code) || (c >= 'A'.code && c <= 'Z'.code) || (c >= '0'.code && c <= '9'.code) || c == '_'.code;
  }
}
