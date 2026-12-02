package polymod.hscript;

using StringTools;

/**
 * Watches script files and reports when they change, so scripts can be reloaded while the game runs.
 * Only works on targets with file system access.
 *
 * ```haxe
 * ScriptWatcher.watchLoadedMods();
 * ScriptWatcher.onChange = files -> {
 *   ScriptWatcher.reloadScripts();
 *   FlxG.resetState();
 * };
 * ```
 */
class ScriptWatcher
{
  /**
   * How often the files are checked, in seconds.
   */
  public static var interval:Float = 1.0;

  /**
   * Called with the paths that changed, were added or were removed.
   */
  public static var onChange:Null<Array<String>->Void> = null;

  public static var watching(default, null):Bool = false;

  public static var folders(default, null):Array<String> = [];

  static var stamps:Map<String, Float> = [];

  static var timer:Null<haxe.Timer> = null;

  /**
   * Starts watching folders for script changes.
   */
  public static function watch(paths:Array<String>, ?callback:Array<String>->Void):Void
  {
    #if sys
    stop();
    folders = [for (path in paths) if (path != null && sys.FileSystem.exists(path)) haxe.io.Path.normalize(path)];
    if (callback != null) onChange = callback;
    stamps = scan();
    watching = true;
    timer = new haxe.Timer(Std.int(Math.max(0.1, interval) * 1000));
    timer.run = function():Void check();
    #end
  }

  /**
   * Watches the folders of every loaded mod.
   */
  public static function watchLoadedMods(?callback:Array<String>->Void):Void
  {
    watch([for (mod in Polymod.getLoadedMods()) mod.modPath], callback);
  }

  public static function stop():Void
  {
    if (timer != null) timer.stop();
    timer = null;
    watching = false;
  }

  /**
   * Checks the files now.
   *
   * @return The paths that changed since the last check.
   */
  public static function check():Array<String>
  {
    #if sys
    if (!watching) return [];
    var current:Map<String, Float> = scan();
    var changed:Array<String> = [];
    for (path => time in current)
    {
      if (!stamps.exists(path) || stamps.get(path) != time) changed.push(path);
    }
    for (path in stamps.keys())
    {
      if (!current.exists(path)) changed.push(path);
    }
    stamps = current;
    if (changed.length > 0 && onChange != null) onChange(changed);
    return changed;
    #else
    return [];
    #end
  }

  /**
   * Parses every script class again.
   * States and objects made from the old classes keep running the old code until they are created again.
   */
  public static function reloadScripts():Void
  {
    polymod.hscript._internal.PolymodScriptClass.clearScriptedClasses();
    Polymod.registerAllScriptClasses();
  }

  static function isScript(path:String):Bool
  {
    for (extension in PolymodConfig.scriptClassExt)
    {
      if (path.endsWith(extension)) return true;
    }
    return false;
  }

  #if sys
  static function scan():Map<String, Float>
  {
    var result:Map<String, Float> = [];
    for (folder in folders) walk(folder, result);
    return result;
  }

  static function walk(folder:String, result:Map<String, Float>):Void
  {
    var entries:Array<String> = [];
    try
    {
      entries = sys.FileSystem.readDirectory(folder);
    }
    catch (_:Dynamic)
    {
      return;
    }
    for (entry in entries)
    {
      var path:String = folder + '/' + entry;
      try
      {
        if (sys.FileSystem.isDirectory(path))
        {
          walk(path, result);
        }
        else if (isScript(path))
        {
          result.set(path, sys.FileSystem.stat(path).mtime.getTime());
        }
      }
      catch (_:Dynamic) {}
    }
  }
  #end
}
