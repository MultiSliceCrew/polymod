package polymod.mods;

import polymod.Polymod.ModMetadata;
import thx.semver.Version;

typedef ModMigration =
{
  var version:String;
  var run:(modId:String) -> Void;
}

typedef ModMigrationResult =
{
  var modId:String;
  var from:String;
  var to:String;
  var ran:Array<String>;
  var failed:Null<String>;
  var error:Null<String>;
}

/**
 * Updates the data a mod saved when the player installs a newer version of it.
 * A mod registers a step for each version that changed its data, and `run` applies the steps between the version that saved the data
 * and the version that is loaded, oldest first. The last version is kept in `ModStorage`, so each step runs once.
 */
class ModMigrations
{
  public static inline final VERSION_KEY:String = '__polymod_data_version';

  static final steps:Map<String, Array<ModMigration>> = [];

  /**
   * Adds a step that brings the data up to `version`.
   */
  public static function add(modId:String, version:String, run:(modId:String) -> Void):Void
  {
    if (modId == null || version == null || run == null || parse(version) == null) return;
    var list:Null<Array<ModMigration>> = steps.get(modId);
    if (list == null) steps.set(modId, list = []);
    list.push({version: version, run: run});
    list.sort((a, b) -> compare(a.version, b.version));
  }

  public static function clear(?modId:String):Void
  {
    if (modId == null) steps.clear();
    else steps.remove(modId);
  }

  /**
   * The version that last saved this mod's data, or null before the first run.
   */
  public static function savedVersion(modId:String):Null<String>
  {
    final value:Dynamic = ModStorage.get(modId, VERSION_KEY);
    return value == null ? null : Std.string(value);
  }

  /**
   * The steps `run` would apply for the loaded version.
   */
  public static function pending(mod:ModMetadata):Array<String>
  {
    final from:Null<String> = savedVersion(mod.id);
    final to:String = Std.string(mod.modVersion);
    if (from == null) return [];
    return [for (step in steps.get(mod.id) ?? []) if (compare(step.version, from) > 0 && compare(step.version, to) <= 0) step.version];
  }

  /**
   * Applies the pending steps for one mod. On the first run there is no old data, so nothing runs and the version is only recorded.
   * When a step throws, the version stays at the last step that worked, so the next run tries again from there.
   */
  public static function run(mod:ModMetadata):ModMigrationResult
  {
    final to:String = Std.string(mod.modVersion);
    final from:Null<String> = savedVersion(mod.id);
    final result:ModMigrationResult = {
      modId: mod.id,
      from: from ?? '',
      to: to,
      ran: [],
      failed: null,
      error: null
    };
    if (from == null)
    {
      ModStorage.set(mod.id, VERSION_KEY, to);
      return result;
    }
    if (compare(from, to) >= 0)
    {
      if (from != to) ModStorage.set(mod.id, VERSION_KEY, to);
      return result;
    }
    for (step in steps.get(mod.id) ?? [])
    {
      if (compare(step.version, from) <= 0 || compare(step.version, to) > 0) continue;
      try
      {
        step.run(mod.id);
        result.ran.push(step.version);
        ModStorage.set(mod.id, VERSION_KEY, step.version);
      }
      catch (e:Dynamic)
      {
        result.failed = step.version;
        result.error = Std.string(e);
        Polymod.warning(MOD_LOAD_FAILED, 'Mod "${mod.id}" could not update its data to ${step.version}: $e');
        return result;
      }
    }
    ModStorage.set(mod.id, VERSION_KEY, to);
    return result;
  }

  /**
   * Runs `run` for a loaded mod by its id. A mod script can add its steps and call this right after.
   */
  public static function runById(modId:String):Null<ModMigrationResult>
  {
    for (mod in Polymod.getLoadedMods())
      if (mod != null && mod.id == modId && mod.modVersion != null) return run(mod);
    return null;
  }

  /**
   * Runs `run` for every loaded mod, or for `mods`.
   */
  public static function runAll(?mods:Array<ModMetadata>):Array<ModMigrationResult>
  {
    return [for (mod in (mods ?? Polymod.getLoadedMods())) if (mod != null && mod.modVersion != null) run(mod)];
  }

  static function parse(value:String):Null<Version>
  {
    try
    {
      return Version.stringToVersion(value);
    }
    catch (e:Dynamic)
    {
      return null;
    }
  }

  static function compare(a:String, b:String):Int
  {
    final va:Null<Version> = parse(a);
    final vb:Null<Version> = parse(b);
    if (va == null || vb == null) return a < b ? -1 : (a > b ? 1 : 0);
    return va > vb ? 1 : (va < vb ? -1 : 0);
  }
}
