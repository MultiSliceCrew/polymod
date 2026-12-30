package polymod.fs;

import haxe.io.Bytes;
import polymod.Polymod;
import polymod.fs.PolymodFileSystem.IFileSystem;
import polymod.util.ThreadSafety.SafeMap;
import thx.semver.VersionRule;
#if lime
import lime.app.Future;
#end

typedef CachedFileSystemStats =
{
  var hits:Int;
  var misses:Int;
  var textEntries:Int;
  var textBytes:Int;
}

class CachedFileSystem implements IFileSystem
{
  public final modRoot:String;

  public final inner:IFileSystem;

  public var cacheText:Bool = true;

  public var maxTextBytes:Int = 16 * 1024 * 1024;

  public var maxTextFileBytes:Int = 512 * 1024;

  final existsCache:SafeMap<Bool> = new SafeMap<Bool>();

  final directoryCache:SafeMap<Bool> = new SafeMap<Bool>();

  final listCache:SafeMap<Array<String>> = new SafeMap<Array<String>>();

  final recursiveCache:SafeMap<Array<String>> = new SafeMap<Array<String>>();

  final modListCache:SafeMap<Array<String>> = new SafeMap<Array<String>>();

  final textCache:SafeMap<String> = new SafeMap<String>();

  final textOrder:Array<String> = [];

  var textBytes:Int = 0;

  var hits:Int = 0;

  var misses:Int = 0;

  public function new(inner:IFileSystem)
  {
    this.inner = inner;
    this.modRoot = inner.modRoot;
  }

  public function clear():Void
  {
    existsCache.clear();
    directoryCache.clear();
    listCache.clear();
    recursiveCache.clear();
    modListCache.clear();
    clearText();
  }

  public function clearText():Void
  {
    lock();
    textCache.clear();
    textOrder.resize(0);
    textBytes = 0;
    unlock();
  }

  #if target.threaded
  final mutex:sys.thread.Mutex = new sys.thread.Mutex();
  #end

  inline function lock():Void
  {
    #if target.threaded
    mutex.acquire();
    #end
  }

  inline function unlock():Void
  {
    #if target.threaded
    mutex.release();
    #end
  }

  function forgetText(path:String):Void
  {
    lock();
    final text:Null<String> = textCache.get(path);
    if (text != null)
    {
      textBytes -= text.length;
      textCache.remove(path);
      textOrder.remove(path);
    }
    unlock();
  }

  function rememberText(path:String, text:String):Void
  {
    lock();
    if (!textCache.exists(path))
    {
      textCache.set(path, text);
      textOrder.push(path);
      textBytes += text.length;
      var dropped:Int = 0;
      while (textBytes > maxTextBytes && textOrder.length - dropped > 1)
      {
        final oldest:String = textOrder[dropped++];
        final old:Null<String> = textCache.get(oldest);
        if (old != null) textBytes -= old.length;
        textCache.remove(oldest);
      }
      if (dropped > 0) textOrder.splice(0, dropped);
    }
    unlock();
  }

  public function invalidate(path:String):Void
  {
    if (path == null) return;
    existsCache.remove(path);
    directoryCache.remove(path);
    listCache.remove(path);
    recursiveCache.remove(path);
    forgetText(path);
    final parent:String = haxe.io.Path.directory(path);
    listCache.remove(parent);
    for (key in [for (key in recursiveCache.keys()) key])
      if (StringTools.startsWith(path, key)) recursiveCache.remove(key);
    modListCache.clear();
  }

  public function stats():CachedFileSystemStats
  {
    var entries:Int = 0;
    for (_ in textCache) entries++;
    return {hits: hits, misses: misses, textEntries: entries, textBytes: textBytes};
  }

  public function exists(path:String):Bool
  {
    if (path == null) return inner.exists(path);
    final cached:Null<Bool> = existsCache.get(path);
    if (cached != null)
    {
      hits++;
      return cached;
    }
    misses++;
    final result:Bool = inner.exists(path);
    existsCache.set(path, result);
    return result;
  }

  public function existsByModId(path:String, modId:String):Bool
  {
    return inner.existsByModId(path, modId);
  }

  public function isDirectory(path:String):Bool
  {
    if (path == null) return inner.isDirectory(path);
    final cached:Null<Bool> = directoryCache.get(path);
    if (cached != null)
    {
      hits++;
      return cached;
    }
    misses++;
    final result:Bool = inner.isDirectory(path);
    directoryCache.set(path, result);
    return result;
  }

  public function onLoadMod(id:String):Void
  {
    clear();
    inner.onLoadMod(id);
  }

  public function onUnloadMod(id:String):Void
  {
    clear();
    inner.onUnloadMod(id);
  }

  public function readDirectory(path:String):Array<String>
  {
    if (path == null) return inner.readDirectory(path);
    final cached:Null<Array<String>> = listCache.get(path);
    if (cached != null)
    {
      hits++;
      return cached.copy();
    }
    misses++;
    final result:Array<String> = inner.readDirectory(path) ?? [];
    listCache.set(path, result.copy());
    return result;
  }

  public function readDirectoryRecursive(path:String):Array<String>
  {
    if (path == null) return inner.readDirectoryRecursive(path);
    final cached:Null<Array<String>> = recursiveCache.get(path);
    if (cached != null)
    {
      hits++;
      return cached.copy();
    }
    misses++;
    final result:Array<String> = inner.readDirectoryRecursive(path) ?? [];
    recursiveCache.set(path, result.copy());
    return result;
  }

  public function readModDirectory(modDir:String, recursive:Bool = true):Array<String>
  {
    if (modDir == null) return inner.readModDirectory(modDir, recursive);
    final key:String = '$modDir|$recursive';
    final cached:Null<Array<String>> = modListCache.get(key);
    if (cached != null)
    {
      hits++;
      return cached.copy();
    }
    misses++;
    final result:Array<String> = inner.readModDirectory(modDir, recursive) ?? [];
    modListCache.set(key, result.copy());
    return result;
  }

  public function getFileContent(path:String):Null<String>
  {
    if (path == null) return inner.getFileContent(path);
    if (cacheText)
    {
      final cached:Null<String> = textCache.get(path);
      if (cached != null)
      {
        hits++;
        return cached;
      }
    }
    misses++;
    final result:Null<String> = inner.getFileContent(path);
    if (cacheText && result != null && result.length <= maxTextFileBytes) rememberText(path, result);
    return result;
  }

  public function getFileBytes(path:String):Null<Bytes>
  {
    return inner.getFileBytes(path);
  }

  public function diskPath(path:String):Null<String>
  {
    return inner.diskPath(path);
  }

  public function getFileBytesByModId(path:String, modId:String):Null<Bytes>
  {
    return inner.getFileBytesByModId(path, modId);
  }

  public function scanMods(?apiVersionRule:VersionRule):Array<ModMetadata>
  {
    return inner.scanMods(apiVersionRule);
  }

  public function scanModDirectoriesForId(modId:String, ?origin:PolymodErrorOrigin):Null<String>
  {
    return inner.scanModDirectoriesForId(modId, origin);
  }

  public function getMetadataByModDir(dir:String, ?origin:PolymodErrorOrigin):Null<ModMetadata>
  {
    return inner.getMetadataByModDir(dir, origin);
  }

  public function getMetadataByModId(modId:String, ?origin:PolymodErrorOrigin):Null<ModMetadata>
  {
    return inner.getMetadataByModId(modId, origin);
  }

  #if lime
  public function loadFileBytes(path:String):Future<Bytes>
  {
    return inner.loadFileBytes(path);
  }

  public function loadFileBytesByModId(path:String, modId:String):Future<Bytes>
  {
    return inner.loadFileBytesByModId(path, modId);
  }
  #end
}
