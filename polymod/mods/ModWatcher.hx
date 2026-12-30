package polymod.mods;

#if sys
import sys.FileSystem;
#if (target.threaded)
import sys.thread.Deque;
import sys.thread.Mutex;
import sys.thread.Thread;
#end
#end

enum abstract ModChangeKind(String) to String
{
  var ADDED = 'added';
  var CHANGED = 'changed';
  var REMOVED = 'removed';
}

typedef ModChange =
{
  var modId:String;
  var modDir:String;
  var path:String;
  var assetId:String;
  var extension:String;
  var kind:ModChangeKind;
}

class ModWatcher
{
  public static var ignoredPrefixes:Array<String> = ['_polymod_', '.git', '.svn', '.ds_store', 'thumbs.db', '.idea', '.vscode'];

  public var interval:Float;
  public var dirs(default, null):Array<String>;
  public var ids(default, null):Array<String>;
  public var running(default, null):Bool = false;
  public var scans(default, null):Int = 0;
  public var files(default, null):Int = 0;
  public var lastScanMs(default, null):Float = 0;
  public var onChange:Null<Array<ModChange>->Void> = null;

  var snapshots:Array<Map<String, Float>> = [];
  var stopRequested:Bool = false;

  #if (sys && target.threaded)
  var queue:Deque<Array<ModChange>> = new Deque();
  var mutex:Mutex = new Mutex();
  #end

  public function new(dirs:Array<String>, ?ids:Array<String>, interval:Float = 1.0)
  {
    this.dirs = dirs != null ? dirs.copy() : [];
    this.ids = ids != null && ids.length == this.dirs.length ? ids.copy() : [for (dir in this.dirs) haxe.io.Path.withoutDirectory(haxe.io.Path.removeTrailingSlashes(dir))];
    this.interval = Math.max(0.1, interval);
  }

  public function start(threaded:Bool = true):Void
  {
    if (running) return;
    running = true;
    stopRequested = false;
    snapshots = [for (dir in dirs) snapshot(dir)];
    files = 0;
    for (map in snapshots)
      for (_ in map)
        files++;
    #if (sys && target.threaded)
    if (threaded)
    {
      Thread.create(loop);
    }
    #end
  }

  public function stop():Void
  {
    running = false;
    stopRequested = true;
  }

  public function poll():Array<ModChange>
  {
    var result:Array<ModChange> = [];
    #if (sys && target.threaded)
    while (true)
    {
      var batch:Null<Array<ModChange>> = queue.pop(false);
      if (batch == null) break;
      for (change in batch)
        result.push(change);
    }
    #end
    if (result.length > 0 && onChange != null) onChange(result);
    return result;
  }

  public function scanNow():Array<ModChange>
  {
    var changes:Array<ModChange> = [];
    #if sys
    var started:Float = haxe.Timer.stamp();
    for (index in 0...dirs.length)
    {
      var previous:Map<String, Float> = index < snapshots.length ? snapshots[index] : new Map();
      var current:Map<String, Float> = snapshot(dirs[index]);
      for (path => stamp in current)
      {
        if (!previous.exists(path)) changes.push(change(index, path, ADDED));
        else if (previous.get(path) != stamp) changes.push(change(index, path, CHANGED));
      }
      for (path in previous.keys())
        if (!current.exists(path)) changes.push(change(index, path, REMOVED));
      #if (target.threaded)
      mutex.acquire();
      #end
      if (index < snapshots.length) snapshots[index] = current;
      else
        snapshots.push(current);
      #if (target.threaded)
      mutex.release();
      #end
    }
    scans++;
    lastScanMs = (haxe.Timer.stamp() - started) * 1000;
    #end
    return changes;
  }

  #if (sys && target.threaded)
  function loop():Void
  {
    while (!stopRequested)
    {
      Sys.sleep(interval);
      if (stopRequested) break;
      try
      {
        var changes = scanNow();
        if (changes.length > 0) queue.add(changes);
      }
      catch (e:Dynamic) {}
    }
  }
  #end

  function change(index:Int, path:String, kind:ModChangeKind):ModChange
  {
    var extension:String = haxe.io.Path.extension(path).toLowerCase();
    return {
      modId: ids[index],
      modDir: dirs[index],
      path: path,
      assetId: assetIdOf(dirs[index], path),
      extension: extension,
      kind: kind
    };
  }

  public static function assetIdOf(dir:String, path:String):String
  {
    final layered:Null<polymod.fs.LayeredFileSystem> = Std.downcast(cast Polymod.getFileSystem(), polymod.fs.LayeredFileSystem);
    if (layered == null) return 'assets/' + path;
    return 'assets/' + layered.assetPathOf(haxe.io.Path.withoutDirectory(haxe.io.Path.removeTrailingSlashes(dir)), path);
  }

  public static function ignored(name:String):Bool
  {
    var lower:String = name.toLowerCase();
    for (prefix in ignoredPrefixes)
      if (StringTools.startsWith(lower, prefix)) return true;
    return StringTools.endsWith(lower, '~') || StringTools.endsWith(lower, '.tmp') || StringTools.endsWith(lower, '.swp');
  }

  public static function snapshot(dir:String):Map<String, Float>
  {
    var result:Map<String, Float> = new Map();
    #if sys
    if (dir == null || !FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) return result;
    var pending:Array<String> = [''];
    while (pending.length > 0)
    {
      var relative:String = pending.pop();
      var full:String = relative.length == 0 ? dir : dir + '/' + relative;
      var entries:Array<String>;
      try
      {
        entries = FileSystem.readDirectory(full);
      }
      catch (e:Dynamic)
      {
        continue;
      }
      for (entry in entries)
      {
        if (ignored(entry)) continue;
        var child:String = relative.length == 0 ? entry : relative + '/' + entry;
        var path:String = dir + '/' + child;
        try
        {
          if (FileSystem.isDirectory(path))
          {
            pending.push(child);
            continue;
          }
          var stat = FileSystem.stat(path);
          result.set(child, stat.mtime.getTime() + stat.size * 0.000001);
        }
        catch (e:Dynamic) {}
      }
    }
    #end
    return result;
  }
}
