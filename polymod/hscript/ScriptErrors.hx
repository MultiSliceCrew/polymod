package polymod.hscript;

typedef ScriptErrorEntry =
{
  var className:String;
  var functionName:String;
  var line:String;
  var message:String;
  var count:Int;
  var firstTime:Float;
  var lastTime:Float;

  /**
   * Advice for the modder from `ScriptErrorHints`, when there is any.
   */
  var ?hint:String;
}

class ScriptErrors
{
  public static var maxEntries:Int = 50;

  public static var onError:Null<ScriptErrorEntry->Void> = null;

  static var entries:Array<ScriptErrorEntry> = [];

  public static function add(className:Null<String>, functionName:Null<String>, line:Null<String>, message:String):ScriptErrorEntry
  {
    final cls:String = className ?? '???';
    final fn:String = functionName ?? '(anonymous)';
    final ln:String = line ?? '???';
    final now:Float = haxe.Timer.stamp();
    var entry:Null<ScriptErrorEntry> = null;
    for (existing in entries)
    {
      if (existing.className == cls && existing.functionName == fn && existing.line == ln && existing.message == message)
      {
        entry = existing;
        break;
      }
    }
    if (entry != null)
    {
      entry.count++;
      entry.lastTime = now;
      entries.remove(entry);
      entries.push(entry);
    }
    else
    {
      entry = {
        className: cls,
        functionName: fn,
        line: ln,
        message: message,
        count: 1,
        firstTime: now,
        lastTime: now,
        hint: ScriptErrorHints.hint(message)
      };
      entries.push(entry);
      while (entries.length > maxEntries)
        entries.shift();
    }
    if (onError != null)
    {
      try
      {
        onError(entry);
      }
      catch (e:Dynamic) {}
    }
    return entry;
  }

  public static function recent(limit:Int = 10):Array<ScriptErrorEntry>
  {
    final start:Int = limit > 0 ? Std.int(Math.max(0, entries.length - limit)) : 0;
    final result:Array<ScriptErrorEntry> = entries.slice(start);
    result.reverse();
    return result;
  }

  public static function count():Int
  {
    return entries.length;
  }

  public static function clear():Void
  {
    entries = [];
  }

  public static function describe(entry:ScriptErrorEntry):String
  {
    final firstLine:String = entry.message.split('\n')[0];
    final hint:String = entry.hint != null ? '\n  Hint: ${entry.hint}' : '';
    return '${entry.className}.${entry.functionName}()#${entry.line}${entry.count > 1 ? ' (x${entry.count})' : ''}: $firstLine$hint';
  }

  public static function report(limit:Int = 10):String
  {
    if (entries.length == 0) return 'No script errors';
    return [for (entry in recent(limit)) describe(entry)].join('\n');
  }
}
