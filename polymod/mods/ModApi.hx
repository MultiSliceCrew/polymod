package polymod.mods;

import polymod.Polymod.ModMetadata;

/**
 * Lets mods use each other: a mod exposes functions that other mods call by name, for example a library mod that adds new note types.
 * Events between mods go through `polymod.hscript.ScriptEvents`. `unload(modId)` removes the functions and the event listeners a mod added,
 * so a reloaded or disabled mod leaves nothing behind.
 */
class ModApi
{
  /**
   * Called when an exposed function throws, so one broken mod doesn't stop the others.
   */
  public static var onError:Null<(modId:String, name:String, error:Dynamic) -> Void> = null;

  static final exported:Map<String, Map<String, Array<Dynamic>->Dynamic>> = [];

  /**
   * Makes `fn` callable by other mods as `ModApi.call(modId, name, args)`.
   */
  public static function expose(modId:String, name:String, fn:Dynamic):Void
  {
    if (modId == null || name == null || fn == null) return;
    var map:Null<Map<String, Array<Dynamic>->Dynamic>> = exported.get(modId);
    if (map == null) exported.set(modId, map = []);
    map.set(name, (args:Array<Dynamic>) -> Reflect.callMethod(null, fn, args ?? []));
  }

  public static function hide(modId:String, name:String):Bool
  {
    final map = exported.get(modId);
    return map != null && map.remove(name);
  }

  public static function has(modId:String, name:String):Bool
  {
    final map = exported.get(modId);
    return map != null && map.exists(name);
  }

  public static function exports(modId:String):Array<String>
  {
    final map = exported.get(modId);
    if (map == null) return [];
    final names:Array<String> = [for (name in map.keys()) name];
    names.sort((a, b) -> a < b ? -1 : (a > b ? 1 : 0));
    return names;
  }

  /**
   * The mods that exposed at least one function.
   */
  public static function providers():Array<String>
  {
    return [for (id => map in exported) if (map.keys().hasNext()) id];
  }

  /**
   * Calls a function another mod exposed. Returns `fallback` when the mod or function is missing or it throws.
   */
  public static function call(modId:String, name:String, ?args:Array<Dynamic>, ?fallback:Dynamic):Dynamic
  {
    final map = exported.get(modId);
    final fn = map?.get(name);
    if (fn == null) return fallback;
    try
    {
      return fn(args ?? []);
    }
    catch (e:Dynamic)
    {
      report(modId, name, e);
      return fallback;
    }
  }

  /**
   * True when the mod is loaded and, if `versionRule` is given (like `">=1.2.0"`), its version matches.
   */
  public static function available(modId:String, ?versionRule:String):Bool
  {
    for (mod in Polymod.getLoadedMods())
    {
      if (mod == null || mod.id != modId) continue;
      if (versionRule == null || versionRule.length == 0) return true;
      try
      {
        return mod.isModCompatible(thx.semver.VersionRule.stringToVersionRule(versionRule));
      }
      catch (e:Dynamic)
      {
        return false;
      }
    }
    return false;
  }

  /**
   * Calls `fn` from each mod that exposed `name`, and returns what they returned by mod id.
   */
  public static function callAll(name:String, ?args:Array<Dynamic>):Map<String, Dynamic>
  {
    final results:Map<String, Dynamic> = [];
    for (modId in providers())
      if (has(modId, name)) results.set(modId, call(modId, name, args));
    return results;
  }

  /**
   * Removes everything a mod exposed or listened to.
   */
  public static function unload(modId:String):Void
  {
    exported.remove(modId);
    polymod.hscript.ScriptEvents.offOwner(modId);
  }

  /**
   * Removes the functions and listeners of mods that are no longer loaded.
   */
  public static function prune(?loaded:Array<ModMetadata>):Array<String>
  {
    final ids:Array<String> = [for (mod in (loaded ?? Polymod.getLoadedMods())) if (mod != null) mod.id];
    final owners:Array<String> = [for (id in exported.keys()) id];
    final removed:Array<String> = [for (owner in owners) if (!ids.contains(owner)) owner];
    for (owner in removed)
      unload(owner);
    return removed;
  }

  public static function clear():Void
  {
    exported.clear();
  }

  static function report(modId:String, name:String, error:Dynamic):Void
  {
    if (onError != null)
    {
      onError(modId, name, error);
      return;
    }
    Polymod.warning(SCRIPT_RUNTIME_EXCEPTION, 'Mod "$modId" failed in "$name": $error');
  }
}
