package polymod.mods;

import haxe.Json;

typedef ModSafeModeState =
{
  var booting:Bool;
  var strikes:Int;
  var mods:Array<String>;
  var lastGood:Array<String>;
  var started:Float;
  var history:Array<{time:Float, mods:Array<String>, healthy:Bool}>;
}

typedef ModSafeModeDecision =
{
  var safeMode:Bool;
  var strikes:Int;
  var suspects:Array<String>;
  var allowed:Array<String>;
  var previousCrashed:Bool;
}

class ModSafeMode
{
  public static var file:String = 'mod-safe-mode.json';

  public static var maxStrikes:Int = 2;

  public static var historySize:Int = 10;

  public static var lastDecision(default, null):Null<ModSafeModeDecision> = null;

  static var bootActive:Bool = false;

  public static function beginBoot(mods:Array<String>):ModSafeModeDecision
  {
    final state = read();
    final crashed:Bool = state.booting;
    if (crashed)
      state.strikes++;
    else
      state.strikes = 0;

    var suspects:Array<String> = [];
    if (crashed && state.strikes >= maxStrikes)
    {
      suspects = [for (id in mods) if (state.lastGood.indexOf(id) < 0) id];
      if (suspects.length == 0)
        suspects = [for (id in mods) if (state.mods.indexOf(id) >= 0) id];
      if (suspects.length == 0)
        suspects = mods.copy();
    }

    final allowed:Array<String> = [for (id in mods) if (suspects.indexOf(id) < 0) id];
    state.booting = true;
    state.mods = allowed;
    state.started = Date.now().getTime();
    write(state);
    bootActive = true;

    lastDecision = {
      safeMode: suspects.length > 0,
      strikes: state.strikes,
      suspects: suspects,
      allowed: allowed,
      previousCrashed: crashed
    };
    return lastDecision;
  }

  public static function markHealthy():Void
  {
    if (!bootActive)
      return;
    bootActive = false;
    final state = read();
    state.booting = false;
    state.strikes = 0;
    state.lastGood = state.mods.copy();
    state.history.push({time: Date.now().getTime(), mods: state.mods.copy(), healthy: true});
    trim(state);
    write(state);
  }

  public static function markCrashed():Void
  {
    final state = read();
    state.history.push({time: Date.now().getTime(), mods: state.mods.copy(), healthy: false});
    trim(state);
    write(state);
  }

  public static function lastGoodMods():Array<String>
  {
    return read().lastGood.copy();
  }

  public static function reset():Void
  {
    bootActive = false;
    write(empty());
  }

  public static function history():Array<{time:Float, mods:Array<String>, healthy:Bool}>
  {
    return read().history.copy();
  }

  static function trim(state:ModSafeModeState):Void
  {
    while (state.history.length > historySize)
      state.history.shift();
  }

  static function empty():ModSafeModeState
  {
    return {booting: false, strikes: 0, mods: [], lastGood: [], started: 0, history: []};
  }

  static function read():ModSafeModeState
  {
    final result = empty();
    #if sys
    try
    {
      if (!sys.FileSystem.exists(file))
        return result;
      final data:Dynamic = Json.parse(sys.io.File.getContent(file));
      result.booting = data.booting == true;
      result.strikes = Std.isOfType(data.strikes, Int) ? data.strikes : 0;
      result.mods = strings(data.mods);
      result.lastGood = strings(data.lastGood);
      result.started = Std.isOfType(data.started, Float) || Std.isOfType(data.started, Int) ? data.started : 0;
      if (Std.isOfType(data.history, Array))
        for (item in (data.history : Array<Dynamic>))
          result.history.push({time: item.time ?? 0, mods: strings(item.mods), healthy: item.healthy == true});
    }
    catch (_:Dynamic) {}
    #end
    return result;
  }

  static function write(state:ModSafeModeState):Void
  {
    #if sys
    try
    {
      final directory = haxe.io.Path.directory(file);
      if (directory.length > 0 && !sys.FileSystem.exists(directory))
        sys.FileSystem.createDirectory(directory);
      final temp = file + '.tmp';
      sys.io.File.saveContent(temp, Json.stringify(state, null, '  '));
      if (sys.FileSystem.exists(file))
        sys.FileSystem.deleteFile(file);
      sys.FileSystem.rename(temp, file);
    }
    catch (_:Dynamic) {}
    #end
  }

  static function strings(value:Dynamic):Array<String>
  {
    if (!Std.isOfType(value, Array))
      return [];
    return [for (item in (value : Array<Dynamic>)) if (item != null) Std.string(item)];
  }
}
