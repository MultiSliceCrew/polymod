package polymod.fs;

import haxe.io.Bytes;
import polymod.Polymod;
import polymod.fs.PolymodFileSystem.IFileSystem;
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

  final existsCache:Map<String, Bool> = [];

  final directoryCache:Map<String, Bool> = [];

  final listCache:Map<String, Array<String>> = [];

  final recursiveCache:Map<String, Array<String>> = [];

  final modListCache:Map<String, Array<String>> = [];

  final textCache:Map<String, String> = [];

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
    textCache.clear();
    textOrder.resize(0);
    textBytes = 0;
  }

  public function invalidate(path:String):Void
  {
    if (path == null) return;
    existsCache.remove(path);
    directoryCache.remove(path);
    listCache.remove(path);
    recursiveCache.remove(path);
    if (textCache.exists(path))
    {
      textBytes -= textCache.get(path).length;
      textCache.remove(path);
      textOrder.remove(path);
    }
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
        textOrder.remove(path);
        textOrder.push(path);
        return cached;
      }
    }
    misses++;
    final result:Null<String> = inner.getFileContent(path);
    if (cacheText && result != null && result.length <= maxTextFileBytes)
    {
      textCache.set(path, result);
      textOrder.push(path);
      textBytes += result.length;
      while (textBytes > maxTextBytes && textOrder.length > 1)
      {
        final oldest:String = textOrder.shift();
        final text:Null<String> = textCache.get(oldest);
        if (text != null) textBytes -= text.length;
        textCache.remove(oldest);
      }
    }
    return result;
  }

  public function getFileBytes(path:String):Null<Bytes>
  {
    return inner.getFileBytes(path);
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
