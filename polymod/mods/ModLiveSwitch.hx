package polymod.mods;

import polymod.Polymod.ModMetadata;
import polymod.mods.ModResolver.ModPlan;

using Lambda;

/**
 * Decides whether a change to the enabled mods can be applied while the game runs, or needs a restart,
 * and lists what has to be reloaded.
 *
 * A restart is needed when a mod that is turned on or off has compiled scripts (CPPIA), native files,
 * or says so in its metadata with `"restartRequired": "true"`. Everything else (images, sounds, data,
 * HScript classes) can be swapped live.
 *
 * ```haxe
 * var plan = ModResolver.enable('my-mod', enabledIds, available);
 * var check = ModLiveSwitch.check(plan, available);
 * if (check.live) ModLiveSwitch.apply(plan, ids -> PolymodHandler.loadMods(ids));
 * else showRestartPrompt(check.reasons);
 * ```
 */
class ModLiveSwitch
{
  /**
   * File patterns that need a restart when a mod adds or removes them.
   */
  public static var restartPatterns:Array<String> = ['.ndll', '.dll', '.so', '.dylib'];

  /**
   * Folders whose files are read only when the game starts, so changing them needs a restart.
   */
  public static var startupFolders:Array<String> = [];

  /**
   * Checks a plan made by `ModResolver`.
   */
  public static function check(plan:ModPlan, available:Array<ModMetadata>):ModLiveCheck
  {
    var reasons:Array<String> = [];
    var touched:Array<String> = plan.added.concat(plan.removed);
    var byId:Map<String, ModMetadata> = [for (mod in available) mod.id => mod];
    var reloadScripts:Bool = false;
    var reloadAssets:Bool = touched.length > 0;

    for (id in touched)
    {
      var mod:Null<ModMetadata> = byId.get(id);
      if (mod == null) continue;

      if (mod.metadata != null && mod.metadata.get('restartRequired') == 'true')
      {
        reasons.push('${mod.title} asks for a restart when it is turned on or off.');
        continue;
      }

      var files:Array<String> = try Polymod.listFilesOfMod(id) catch (e:Dynamic) [];
      for (file in files)
      {
        var lower:String = file.toLowerCase();

        if (PolymodConfig.cppiaClassExt.exists(ext -> StringTools.endsWith(lower, ext)))
        {
          reasons.push('${mod.title} has compiled scripts.');
          break;
        }

        if (restartPatterns.exists(pattern -> StringTools.endsWith(lower, pattern)))
        {
          reasons.push('${mod.title} has native files.');
          break;
        }

        if (startupFolders.exists(folder -> StringTools.startsWith(StringTools.replace(lower, '\\', '/'), folder)))
        {
          reasons.push('${mod.title} changes files the game reads only when it starts ($file).');
          break;
        }

        if (!reloadScripts && PolymodConfig.scriptClassExt.exists(ext -> StringTools.endsWith(lower, ext))) reloadScripts = true;
      }
    }

    return {
      live: reasons.length == 0 && plan.ok,
      reasons: plan.ok ? reasons : reasons.concat(['The new mod list has problems:\n' + ModResolver.describe(plan)]),
      reloadScripts: reloadScripts,
      reloadAssets: reloadAssets,
      enabled: plan.enabled.copy()
    };
  }

  /**
   * Applies a plan while the game runs, when `check` allows it.
   * @param reload Loads the given mod ids, in order, like the game's own mod reload.
   * @return Whether the plan was applied. When `false`, nothing changed and a restart is needed.
   */
  public static function apply(plan:ModPlan, available:Array<ModMetadata>, reload:Array<String>->Void):Bool
  {
    var result:ModLiveCheck = check(plan, available);
    if (!result.live) return false;

    if (result.reloadScripts) polymod.hscript._internal.ModuleParseCache.clear();
    reload(result.enabled);
    return true;
  }
}

typedef ModLiveCheck =
{
  /**
   * Whether the change can be applied without restarting.
   */
  var live:Bool;

  /**
   * Why a restart is needed, in plain words.
   */
  var reasons:Array<String>;

  /**
   * Whether scripts have to be loaded again.
   */
  var reloadScripts:Bool;

  /**
   * Whether cached assets have to be loaded again.
   */
  var reloadAssets:Bool;

  /**
   * The mods to load, in order.
   */
  var enabled:Array<String>;
}
