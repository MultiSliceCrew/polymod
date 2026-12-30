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
  var diskHits:Int;
  var diskWrites:Int;
}

class ModuleParseCache
{
  public static var enabled:Bool = true;

  public static var maxEntries:Int = 2048;

  public static var maxCharacters:Int = 64 * 1024 * 1024;

  /**
   * Folder where parsed scripts are kept between runs, so the next start skips parsing scripts that
   * did not change. `null` (the default) keeps them only in memory. Only on targets with a file system.
   */
  public static var diskFolder:Null<String> = null;

  /**
   * Changes whenever the parsed format changes, so old files in `diskFolder` are not used.
   */
  public static inline final DISK_FORMAT:String = 'polymod-ast-3';

  static var diskHits:Int = 0;

  static var diskWrites:Int = 0;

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
    final decls:Array<ModuleDecl> = parseWithDisk(content, origin);
    lock();
    final previous:Null<ModuleParseCacheEntry> = entries.get(origin);
    if (previous != null) characters -= previous.content.length;
    entries.set(origin, {content: content, decls: decls, lastUsed: tick});
    characters += content.length;
    trim();
    unlock();
    return decls;
  }

  static function parseWithDisk(content:String, origin:String):Array<ModuleDecl>
  {
    #if sys
    final folder:Null<String> = diskFolder;
    if (folder == null) return new Parser().parseModule(content, origin);
    final path:String = haxe.io.Path.join([folder, haxe.crypto.Md5.encode(DISK_FORMAT + '\n' + origin + '\n' + content) + '.ast']);
    try
    {
      if (sys.FileSystem.exists(path))
      {
        final stored:Dynamic = haxe.Unserializer.run(sys.io.File.getContent(path));
        if (Std.isOfType(stored, Array))
        {
          lock();
          diskHits++;
          unlock();
          return ModuleTree.rebuild(cast stored);
        }
      }
    }
    catch (_:Dynamic) {}
    final decls:Array<ModuleDecl> = new Parser().parseModule(content, origin);
    try
    {
      if (!sys.FileSystem.exists(folder)) sys.FileSystem.createDirectory(folder);
      final serializer:haxe.Serializer = new haxe.Serializer();
      serializer.useCache = true;
      serializer.serialize(decls);
      final temp:String = path + '.' + Std.random(0x7FFFFFFF) + '.tmp';
      sys.io.File.saveContent(temp, serializer.toString());
      if (sys.FileSystem.exists(path)) sys.FileSystem.deleteFile(path);
      sys.FileSystem.rename(temp, path);
      lock();
      diskWrites++;
      unlock();
    }
    catch (_:Dynamic) {}
    return decls;
    #else
    return new Parser().parseModule(content, origin);
    #end
  }

  /**
   * Deletes the files in `diskFolder` that were not used for `maxAgeDays` days. Returns how many were deleted.
   */
  public static function pruneDisk(maxAgeDays:Float = 30):Int
  {
    var removed:Int = 0;
    #if sys
    final folder:Null<String> = diskFolder;
    if (folder == null || !sys.FileSystem.exists(folder)) return 0;
    final limit:Float = Date.now().getTime() - maxAgeDays * 24 * 60 * 60 * 1000;
    for (file in sys.FileSystem.readDirectory(folder))
    {
      if (!StringTools.endsWith(file, '.ast') && !StringTools.endsWith(file, '.tmp')) continue;
      final path:String = haxe.io.Path.join([folder, file]);
      try
      {
        if (sys.FileSystem.stat(path).mtime.getTime() < limit)
        {
          sys.FileSystem.deleteFile(path);
          removed++;
        }
      }
      catch (_:Dynamic) {}
    }
    #end
    return removed;
  }

  /**
   * Deletes every file in `diskFolder`.
   */
  public static function clearDisk():Void
  {
    #if sys
    final folder:Null<String> = diskFolder;
    if (folder == null || !sys.FileSystem.exists(folder)) return;
    for (file in sys.FileSystem.readDirectory(folder))
      if (StringTools.endsWith(file, '.ast') || StringTools.endsWith(file, '.tmp'))
        try sys.FileSystem.deleteFile(haxe.io.Path.join([folder, file])) catch (_:Dynamic) {}
    #end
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
    diskHits = 0;
    diskWrites = 0;
  }

  public static function stats():ModuleParseCacheStats
  {
    var count:Int = 0;
    for (_ in entries) count++;
    return {
      entries: count,
      hits: hits,
      misses: misses,
      evictions: evictions,
      characters: characters,
      diskHits: diskHits,
      diskWrites: diskWrites
    };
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
