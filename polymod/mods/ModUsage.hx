package polymod.mods;

#if sys
import haxe.Json;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

typedef ModUsageEntry =
{
  var id:String;
  var loads:Int;
  var seconds:Float;
  var firstUsed:Float;
  var lastUsed:Float;
}

class ModUsage
{
  public static var path:String = 'mods/_polymod_usage.json';

  static var entries:Null<Map<String, ModUsageEntry>> = null;

  static final active:Map<String, Float> = [];

  static var dirty:Bool = false;

  static function data():Map<String, ModUsageEntry>
  {
    if (entries != null) return entries;
    entries = [];
    try
    {
      if (FileSystem.exists(path))
      {
        final raw:Array<Dynamic> = Json.parse(File.getContent(path));
        for (item in raw)
        {
          if (item == null || item.id == null) continue;
          entries.set(item.id, {
            id: item.id,
            loads: item.loads ?? 0,
            seconds: item.seconds ?? 0,
            firstUsed: item.firstUsed ?? 0,
            lastUsed: item.lastUsed ?? 0
          });
        }
      }
    }
    catch (_:Dynamic) {}
    return entries;
  }

  static function entry(id:String):ModUsageEntry
  {
    var value:Null<ModUsageEntry> = data().get(id);
    if (value == null)
    {
      final now:Float = Date.now().getTime();
      value = {id: id, loads: 0, seconds: 0, firstUsed: now, lastUsed: now};
      data().set(id, value);
    }
    return value;
  }

  public static function loaded(ids:Array<String>):Void
  {
    final now:Float = Date.now().getTime();
    for (id in [for (key in active.keys()) key])
      if (!ids.contains(id)) stop(id);
    for (id in ids)
    {
      if (active.exists(id)) continue;
      final value:ModUsageEntry = entry(id);
      value.loads++;
      value.lastUsed = now;
      active.set(id, haxe.Timer.stamp());
    }
    dirty = true;
  }

  public static function stop(id:String):Void
  {
    final started:Null<Float> = active.get(id);
    if (started == null) return;
    active.remove(id);
    final value:ModUsageEntry = entry(id);
    value.seconds += haxe.Timer.stamp() - started;
    value.lastUsed = Date.now().getTime();
    dirty = true;
  }

  public static function flush(force:Bool = false):Bool
  {
    final stamp:Float = haxe.Timer.stamp();
    for (id => started in active)
    {
      final value:ModUsageEntry = entry(id);
      value.seconds += stamp - started;
      value.lastUsed = Date.now().getTime();
      active.set(id, stamp);
      dirty = true;
    }
    if (!dirty && !force) return false;
    try
    {
      final directory:String = Path.directory(path);
      if (directory != '' && !FileSystem.exists(directory)) FileSystem.createDirectory(directory);
      final list:Array<ModUsageEntry> = [for (value in data()) value];
      list.sort((a, b) -> a.id < b.id ? -1 : (a.id > b.id ? 1 : 0));
      File.saveContent(path, Json.stringify(list, null, '  '));
      dirty = false;
      return true;
    }
    catch (_:Dynamic)
    {
      return false;
    }
  }

  public static function get(id:String):Null<ModUsageEntry>
  {
    final value:Null<ModUsageEntry> = data().get(id);
    if (value == null) return null;
    final started:Null<Float> = active.get(id);
    return started == null ? value : {
      id: value.id,
      loads: value.loads,
      seconds: value.seconds + haxe.Timer.stamp() - started,
      firstUsed: value.firstUsed,
      lastUsed: Date.now().getTime()
    };
  }

  public static function recent(limit:Int = 10):Array<ModUsageEntry>
  {
    final list:Array<ModUsageEntry> = [for (id in data().keys()) get(id)];
    list.sort((a, b) -> a.lastUsed > b.lastUsed ? -1 : (a.lastUsed < b.lastUsed ? 1 : 0));
    return list.slice(0, limit);
  }

  public static function mostPlayed(limit:Int = 10):Array<ModUsageEntry>
  {
    final list:Array<ModUsageEntry> = [for (id in data().keys()) get(id)];
    list.sort((a, b) -> a.seconds > b.seconds ? -1 : (a.seconds < b.seconds ? 1 : 0));
    return list.slice(0, limit);
  }

  public static function forget(id:String):Void
  {
    active.remove(id);
    if (data().remove(id)) dirty = true;
  }

  public static function reset():Void
  {
    active.clear();
    entries = [];
    dirty = true;
  }
}
#end
