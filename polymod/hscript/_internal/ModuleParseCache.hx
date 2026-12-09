package polymod.hscript._internal;

import polymod.hscript._internal.Expr;

typedef ModuleParseCacheEntry =
{
  var content:String;
  var decls:Array<ModuleDecl>;
  var lastUsed:Int;
}

typedef ModuleParseCacheStats =
{
  var entries:Int;
  var hits:Int;
  var misses:Int;
  var evictions:Int;
  var characters:Int;
}

class ModuleParseCache
{
  public static var enabled:Bool = true;

  public static var maxEntries:Int = 2048;

  public static var maxCharacters:Int = 64 * 1024 * 1024;

  static var entries:Map<String, ModuleParseCacheEntry> = [];

  static var tick:Int = 0;

  static var hits:Int = 0;

  static var misses:Int = 0;

  static var evictions:Int = 0;

  static var characters:Int = 0;

  #if target.threaded
  static final mutex:sys.thread.Mutex = new sys.thread.Mutex();
  #end

  static inline function lock():Void
  {
    #if target.threaded
    mutex.acquire();
    #end
  }

  static inline function unlock():Void
  {
    #if target.threaded
    mutex.release();
    #end
  }

  public static function parse(content:String, origin:String):Array<ModuleDecl>
  {
    if (!enabled) return new Parser().parseModule(content, origin);
    lock();
    final entry:Null<ModuleParseCacheEntry> = entries.get(origin);
    tick++;
    if (entry != null && entry.content == content)
    {
      hits++;
      entry.lastUsed = tick;
      unlock();
      return entry.decls;
    }
    misses++;
    unlock();
    final decls:Array<ModuleDecl> = new Parser().parseModule(content, origin);
    lock();
    final previous:Null<ModuleParseCacheEntry> = entries.get(origin);
    if (previous != null) characters -= previous.content.length;
    entries.set(origin, {content: content, decls: decls, lastUsed: tick});
    characters += content.length;
    trim();
    unlock();
    return decls;
  }

  public static function invalidate(origin:String):Bool
  {
    lock();
    final result:Bool = remove(origin);
    unlock();
    return result;
  }

  static function remove(origin:String):Bool
  {
    final entry:Null<ModuleParseCacheEntry> = entries.get(origin);
    if (entry == null) return false;
    characters -= entry.content.length;
    return entries.remove(origin);
  }

  public static function invalidateMatching(filter:String->Bool):Int
  {
    var removed:Int = 0;
    lock();
    for (origin in [for (key in entries.keys()) key])
      if (filter(origin) && remove(origin)) removed++;
    unlock();
    return removed;
  }

  public static function clear():Void
  {
    lock();
    entries = [];
    characters = 0;
    unlock();
  }

  public static function resetStats():Void
  {
    hits = 0;
    misses = 0;
    evictions = 0;
  }

  public static function stats():ModuleParseCacheStats
  {
    var count:Int = 0;
    for (_ in entries) count++;
    return {entries: count, hits: hits, misses: misses, evictions: evictions, characters: characters};
  }

  public static function hitRate():Float
  {
    final total:Int = hits + misses;
    return total == 0 ? 0 : hits / total;
  }

  static function trim():Void
  {
    var count:Int = 0;
    for (_ in entries) count++;
    while (count > maxEntries || (characters > maxCharacters && count > 1))
    {
      var oldestKey:Null<String> = null;
      var oldest:Int = 0x7FFFFFFF;
      for (key => entry in entries)
        if (entry.lastUsed < oldest)
        {
          oldest = entry.lastUsed;
          oldestKey = key;
        }
      if (oldestKey == null) break;
      remove(oldestKey);
      evictions++;
      count--;
    }
  }
}
