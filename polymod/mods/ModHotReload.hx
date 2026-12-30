package polymod.mods;

import polymod.Polymod.ModMetadata;
import polymod.mods.ModWatcher.ModChange;

using StringTools;

typedef ModReloadEvent =
{
  var changes:Array<ModChange>;
  var scripts:Array<String>;
  var data:Array<String>;
  var images:Array<String>;
  var audio:Array<String>;
  var other:Array<String>;
  var mods:Array<String>;
  var added:Array<String>;
  var removed:Array<String>;
  var scriptsReloaded:Bool;
  var cacheCleared:Bool;
  var error:Null<String>;
}

class ModHotReload
{
  public static var imageExtensions:Array<String> = ['png', 'jpg', 'jpeg', 'bmp', 'astc', 'ktx', 'ktx2', 'webp', 'gif'];
  public static var audioExtensions:Array<String> = ['ogg', 'mp3', 'wav', 'flac', 'opus'];
  public static var dataExtensions:Array<String> = ['json', 'jsonc', 'xml', 'txt', 'csv', 'yaml', 'yml', 'fnfc', 'frag', 'vert', 'lua'];

  /**
   * Seconds to wait after the last change before reloading, so saving many files at once reloads only once.
   */
  public static var debounce:Float = 0.35;

  public static var reloadScripts:Bool = true;

  public static var clearAssetCache:Bool = true;

  public static var enabled:Bool = true;

  public static var running(get, never):Bool;

  public static var reloads(default, null):Int = 0;

  public static var lastEvent(default, null):Null<ModReloadEvent> = null;

  static var watcher:Null<ModWatcher> = null;
  static var threaded:Bool = true;
  static var pending:Array<ModChange> = [];
  static var lastChangeAt:Float = 0;
  static var lastScanAt:Float = 0;
  static var listeners:Array<ModReloadEvent->Void> = [];
  static var beforeListeners:Array<ModReloadEvent->Void> = [];

  /**
   * Starts watching the folders of the loaded mods, or of `mods` when given. Call `update()` every frame.
   */
  public static function start(?mods:Array<ModMetadata>, interval:Float = 0.5, threaded:Bool = true):Bool
  {
    stop();
    final list:Array<ModMetadata> = [for (mod in (mods ?? Polymod.getLoadedMods())) if (mod != null && mod.modPath != null) mod];
    if (list.length == 0) return false;
    ModHotReload.threaded = threaded;
    watcher = new ModWatcher([for (mod in list) mod.modPath], [for (mod in list) mod.id], interval);
    watcher.start(threaded);
    pending = [];
    lastScanAt = now();
    return true;
  }

  public static function stop():Void
  {
    if (watcher != null) watcher.stop();
    watcher = null;
    pending = [];
  }

  public static function onReload(listener:ModReloadEvent->Void):Void
  {
    if (listener != null && !listeners.contains(listener)) listeners.push(listener);
  }

  public static function onBeforeReload(listener:ModReloadEvent->Void):Void
  {
    if (listener != null && !beforeListeners.contains(listener)) beforeListeners.push(listener);
  }

  public static function removeListener(listener:ModReloadEvent->Void):Void
  {
    listeners.remove(listener);
    beforeListeners.remove(listener);
  }

  /**
   * Collects file changes and reloads once they settle. Returns the reload that happened this call, if any.
   */
  public static function update():Null<ModReloadEvent>
  {
    if (watcher == null || !enabled) return null;
    final time:Float = now();
    var changes:Array<ModChange> = watcher.poll();
    if (!threaded && time - lastScanAt >= watcher.interval)
    {
      lastScanAt = time;
      changes = changes.concat(watcher.scanNow());
    }
    if (changes.length > 0)
    {
      for (change in changes)
        pending.push(change);
      lastChangeAt = time;
    }
    if (pending.length == 0 || time - lastChangeAt < debounce) return null;
    final batch:Array<ModChange> = pending;
    pending = [];
    return apply(batch);
  }

  /**
   * Reloads right away for the given changes.
   */
  public static function apply(changes:Array<ModChange>):ModReloadEvent
  {
    final event:ModReloadEvent = classify(merge(changes));
    for (listener in beforeListeners.copy())
      call(listener, event);

    try
    {
      if (clearAssetCache && (event.data.length + event.images.length + event.audio.length + event.other.length > 0 || event.scripts.length > 0))
      {
        Polymod.clearCache();
        event.cacheCleared = true;
      }
      if (reloadScripts && event.scripts.length > 0)
      {
        Polymod.clearScriptParseCache();
        polymod.hscript.ScriptWatcher.reloadScripts();
        event.scriptsReloaded = true;
      }
    }
    catch (e:Dynamic)
    {
      event.error = Std.string(e);
    }

    reloads++;
    lastEvent = event;
    for (listener in listeners.copy())
      call(listener, event);
    return event;
  }

  /**
   * Reloads everything now, as if every file of the watched mods changed.
   */
  public static function reloadAll():ModReloadEvent
  {
    final changes:Array<ModChange> = [];
    if (watcher != null)
    {
      for (i in 0...watcher.dirs.length)
        for (path in ModWatcher.snapshot(watcher.dirs[i]).keys())
          changes.push({
            modId: watcher.ids[i],
            modDir: watcher.dirs[i],
            path: path,
            assetId: ModWatcher.assetIdOf(watcher.dirs[i], path),
            extension: haxe.io.Path.extension(path).toLowerCase(),
            kind: CHANGED
          });
    }
    return apply(changes);
  }

  public static function categoryOf(change:ModChange):String
  {
    if (isScript(change.path)) return 'scripts';
    if (imageExtensions.contains(change.extension)) return 'images';
    if (audioExtensions.contains(change.extension)) return 'audio';
    if (dataExtensions.contains(change.extension)) return 'data';
    return 'other';
  }

  public static function isScript(path:String):Bool
  {
    final lower:String = path.toLowerCase();
    for (extension in PolymodConfig.scriptClassExt)
      if (extension != null && extension.length > 0 && lower.endsWith(extension.toLowerCase())) return true;
    final scriptExt:Null<String> = PolymodConfig.scriptExt;
    return scriptExt != null && scriptExt.length > 0 && scriptExt != '.txt' && lower.endsWith(scriptExt.toLowerCase());
  }

  static function classify(changes:Array<ModChange>):ModReloadEvent
  {
    final event:ModReloadEvent = {
      changes: changes,
      scripts: [],
      data: [],
      images: [],
      audio: [],
      other: [],
      mods: [],
      added: [],
      removed: [],
      scriptsReloaded: false,
      cacheCleared: false,
      error: null
    };
    for (change in changes)
    {
      final list:Array<String> = switch (categoryOf(change))
      {
        case 'scripts': event.scripts;
        case 'images': event.images;
        case 'audio': event.audio;
        case 'data': event.data;
        default: event.other;
      }
      if (!list.contains(change.assetId)) list.push(change.assetId);
      if (!event.mods.contains(change.modId)) event.mods.push(change.modId);
      if (change.kind == ADDED) event.added.push(change.assetId);
      else if (change.kind == REMOVED) event.removed.push(change.assetId);
    }
    return event;
  }

  static function merge(changes:Array<ModChange>):Array<ModChange>
  {
    final byKey:Map<String, ModChange> = new Map();
    final order:Array<String> = [];
    for (change in changes ?? [])
    {
      final key:String = change.modDir + '|' + change.path;
      final previous:Null<ModChange> = byKey.get(key);
      if (previous == null)
      {
        order.push(key);
        byKey.set(key, change);
        continue;
      }
      if (previous.kind == ADDED && change.kind == REMOVED)
      {
        byKey.remove(key);
        order.remove(key);
      }
      else if (previous.kind == ADDED)
      {
        continue;
      }
      else
      {
        byKey.set(key, change);
      }
    }
    return [for (key in order) if (byKey.exists(key)) byKey.get(key)];
  }

  static function call(listener:ModReloadEvent->Void, event:ModReloadEvent):Void
  {
    try
    {
      listener(event);
    }
    catch (e:Dynamic)
    {
      if (event.error == null) event.error = Std.string(e);
    }
  }

  static inline function now():Float
  {
    return haxe.Timer.stamp();
  }

  static function get_running():Bool
  {
    return watcher != null && watcher.running;
  }
}
