package polymod.hscript;

typedef ScriptProfileEntry =
{
  var name:String;
  var calls:Int;
  var totalMs:Float;
  var maxMs:Float;
}

class ScriptProfiler
{
  public static var enabled:Bool = false;

  static var entries:Map<String, ScriptProfileEntry> = [];

  static var startedAt:Float = 0;

  public static function start():Void
  {
    reset();
    enabled = true;
  }

  public static function stop():Void
  {
    enabled = false;
  }

  public static function reset():Void
  {
    entries = [];
    startedAt = haxe.Timer.stamp();
  }

  public static inline function now():Float
  {
    return haxe.Timer.stamp();
  }

  public static function record(className:String, fnName:String, startTime:Float):Void
  {
    if (!enabled) return;
    final ms:Float = (haxe.Timer.stamp() - startTime) * 1000;
    final key:String = className + '.' + fnName;
    var entry:Null<ScriptProfileEntry> = entries.get(key);
    if (entry == null)
    {
      entry = {name: key, calls: 0, totalMs: 0, maxMs: 0};
      entries.set(key, entry);
    }
    entry.calls++;
    entry.totalMs += ms;
    if (ms > entry.maxMs) entry.maxMs = ms;
  }

  public static function top(limit:Int = 10, sortBy:String = 'total'):Array<ScriptProfileEntry>
  {
    final list:Array<ScriptProfileEntry> = [for (entry in entries) entry];
    list.sort((a, b) -> {
      final va:Float = sortBy == 'max' ? a.maxMs : (sortBy == 'calls' ? a.calls : a.totalMs);
      final vb:Float = sortBy == 'max' ? b.maxMs : (sortBy == 'calls' ? b.calls : b.totalMs);
      return va < vb ? 1 : (va > vb ? -1 : 0);
    });
    return limit > 0 ? list.slice(0, limit) : list;
  }

  public static function totalMs():Float
  {
    var total:Float = 0;
    for (entry in entries)
      total += entry.totalMs;
    return total;
  }

  public static function report(limit:Int = 15, sortBy:String = 'total'):String
  {
    final seconds:Float = Math.max(0.001, haxe.Timer.stamp() - startedAt);
    final lines:Array<String> = ['Script profile over ${round(seconds)}s, ${round(totalMs())}ms in scripts'];
    for (entry in top(limit, sortBy))
    {
      lines.push('  ${entry.name}: ${entry.calls} calls, ${round(entry.totalMs)}ms total, ${round(entry.totalMs / Math.max(1, entry.calls))}ms avg, ${round(entry.maxMs)}ms max');
    }
    return lines.join('\n');
  }

  static inline function round(value:Float):Float
  {
    return Math.round(value * 100) / 100;
  }
}
