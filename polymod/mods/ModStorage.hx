package polymod.mods;

import haxe.Json;

class ModStorage
{
  public static var directory:String = 'mod-data';
  public static var autoFlush:Bool = true;

  static final stores:Map<String, Map<String, Dynamic>> = [];
  static final dirty:Map<String, Bool> = [];

  public static function get(modId:String, key:String, ?fallback:Dynamic):Dynamic
  {
    final store:Map<String, Dynamic> = load(modId);
    return store.exists(key) ? store.get(key) : fallback;
  }

  public static function set(modId:String, key:String, value:Dynamic):Void
  {
    load(modId).set(key, value);
    changed(modId);
  }

  public static function exists(modId:String, key:String):Bool
  {
    return load(modId).exists(key);
  }

  public static function remove(modId:String, key:String):Bool
  {
    final removed:Bool = load(modId).remove(key);
    if (removed) changed(modId);
    return removed;
  }

  public static function keys(modId:String):Array<String>
  {
    final result:Array<String> = [for (key in load(modId).keys()) key];
    result.sort((a, b) -> a < b ? -1 : (a > b ? 1 : 0));
    return result;
  }

  public static function increment(modId:String, key:String, amount:Float = 1):Float
  {
    final current:Dynamic = get(modId, key, 0);
    final value:Float = (Std.isOfType(current, Float) || Std.isOfType(current, Int) ? (current : Float) : 0) + amount;
    set(modId, key, value);
    return value;
  }

  public static function clear(modId:String):Void
  {
    stores.set(modId, []);
    changed(modId);
  }

  public static function flush(?modId:String):Bool
  {
    var ok:Bool = true;
    final ids:Array<String> = modId != null ? [modId] : [for (id in dirty.keys()) id];
    for (id in ids)
    {
      if (!dirty.exists(id)) continue;
      if (write(id)) dirty.remove(id);
      else
        ok = false;
    }
    return ok;
  }

  public static function unload(modId:String):Void
  {
    flush(modId);
    stores.remove(modId);
  }

  public static function pathOf(modId:String):String
  {
    return haxe.io.Path.join([directory, safeName(modId) + '.json']);
  }

  static function load(modId:String):Map<String, Dynamic>
  {
    var store:Null<Map<String, Dynamic>> = stores.get(modId);
    if (store != null) return store;
    store = [];
    #if sys
    final path:String = pathOf(modId);
    try
    {
      if (sys.FileSystem.exists(path))
      {
        final data:Dynamic = Json.parse(sys.io.File.getContent(path));
        if (data != null) for (field in Reflect.fields(data))
          store.set(field, Reflect.field(data, field));
      }
    }
    catch (e:Dynamic) {}
    #end
    stores.set(modId, store);
    return store;
  }

  static function changed(modId:String):Void
  {
    dirty.set(modId, true);
    if (autoFlush) flush(modId);
  }

  static function write(modId:String):Bool
  {
    #if sys
    try
    {
      final store:Map<String, Dynamic> = load(modId);
      final data:Dynamic = {};
      for (key => value in store)
        Reflect.setField(data, key, value);
      if (!sys.FileSystem.exists(directory)) sys.FileSystem.createDirectory(directory);
      final path:String = pathOf(modId);
      final temp:String = path + '.tmp';
      sys.io.File.saveContent(temp, Json.stringify(data, '  '));
      if (sys.FileSystem.exists(path)) sys.FileSystem.deleteFile(path);
      sys.FileSystem.rename(temp, path);
      return true;
    }
    catch (e:Dynamic)
    {
      return false;
    }
    #else
    return true;
    #end
  }

  static function safeName(modId:String):String
  {
    final buffer:StringBuf = new StringBuf();
    for (i in 0...modId.length)
    {
      final code:Int = StringTools.fastCodeAt(modId, i);
      final ok:Bool = (code >= 'a'.code && code <= 'z'.code) || (code >= 'A'.code && code <= 'Z'.code) || (code >= '0'.code && code <= '9'.code)
        || code == '-'.code || code == '_'.code || code == '.'.code;
      buffer.addChar(ok ? code : '_'.code);
    }
    final result:String = buffer.toString();
    return result.length == 0 || result == '.' || result == '..' ? '_' : result;
  }
}
