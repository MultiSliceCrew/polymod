package polymod.mods;

import polymod.Polymod.ModMetadata;
import polymod.util.ThreadSafety.SafeMap;

using StringTools;

enum abstract ModProblemKind(String) to String
{
  var METADATA = 'metadata';

  var MANIFEST = 'manifest';

  var CONTENT = 'content';

  var GAME_VERSION = 'game_version';

  var ICON = 'icon';

  var DEPENDENCY = 'dependency';

  var CYCLE = 'cycle';

  var INCOMPATIBLE = 'incompatible';

  var API_VERSION = 'api_version';

  var DUPLICATE = 'duplicate';

  var OTHER = 'other';
}

typedef ModProblem =
{
  var modId:String;

  var kind:ModProblemKind;

  var message:String;

  var serious:Bool;
}

class ModProblems
{
  public static var onProblem:Null<ModProblem->Void> = null;

  public static var gameVersion:String = '';

  static final problems:SafeMap<Array<ModProblem>> = new SafeMap<Array<ModProblem>>();

  static final seen:SafeMap<Bool> = new SafeMap<Bool>();

  public static function report(modId:String, kind:ModProblemKind, message:String, serious:Bool = false):Bool
  {
    final list:Array<ModProblem> = of(modId);
    for (problem in list)
      if (problem.kind == kind && problem.message == message) return false;

    final problem:ModProblem = {modId: modId, kind: kind, message: message, serious: serious};
    problems.set(modId, list.concat([problem]));

    final key:String = '$modId|$kind|$message';
    if (seen.exists(key)) return false;
    seen.set(key, true);
    if (onProblem != null)
    {
      try
      {
        onProblem(problem);
      }
      catch (e:Dynamic)
      {
        Polymod.warning(MOD_LOAD_FAILED, 'ModProblems.onProblem failed: $e');
      }
    }
    return true;
  }

  public static function of(modId:String):Array<ModProblem>
  {
    final list:Null<Array<ModProblem>> = problems.get(modId);
    if (list == null) return [];
    return list.filter(problem -> problem.serious).concat(list.filter(problem -> !problem.serious));
  }

  public static function all():Array<ModProblem>
  {
    final ids:Array<String> = [for (id in problems.keys()) id];
    ids.sort(Reflect.compare);
    final result:Array<ModProblem> = [];
    for (id in ids)
      for (problem in of(id)) result.push(problem);
    return result;
  }

  public static function has(modId:String, seriousOnly:Bool = false):Bool
  {
    for (problem in of(modId))
      if (!seriousOnly || problem.serious) return true;
    return false;
  }

  public static function clear(?modId:String, ?kind:ModProblemKind):Void
  {
    final ids:Array<String> = modId != null ? [modId] : [for (id in problems.keys()) id];
    for (id in ids)
    {
      final left:Array<ModProblem> = kind == null ? [] : of(id).filter(problem -> problem.kind != kind);
      if (left.length == 0) problems.remove(id);
      else
        problems.set(id, left);
    }
  }

  public static function check(enabled:Array<ModMetadata>, ?installed:Array<ModMetadata>):Array<ModProblem>
  {
    clear(null, DEPENDENCY);
    clear(null, CYCLE);
    clear(null, INCOMPATIBLE);
    clear(null, GAME_VERSION);

    final result:Array<ModProblem> = [];
    function add(modId:String, kind:ModProblemKind, message:String, serious:Bool):Void
    {
      report(modId, kind, message, serious);
      result.push({modId: modId, kind: kind, message: message, serious: serious});
    }

    final load:ModLoadOrder.ModLoadReport = ModLoadOrder.analyze(enabled, installed ?? enabled);
    for (entry in load.missing)
      add(entry.mod, DEPENDENCY, entry.installed ? 'Needs "${entry.dependency}", which is turned off.' : 'Needs "${entry.dependency}", which is not installed.', true);
    for (entry in load.wrongVersion)
      add(entry.mod, DEPENDENCY, 'Needs "${entry.dependency}" ${entry.rule}, but version ${entry.foundVersion} is installed.', true);
    for (cycle in ModDependencyGraph.cycles(enabled))
      for (id in cycle)
        add(id, CYCLE, 'These mods need each other: ${cycle.concat([cycle[0]]).join(' -> ')}.', false);
    for (pair in load.incompatible)
    {
      add(pair.a, INCOMPATIBLE, 'Can\'t be used together with "${pair.b}".', true);
      add(pair.b, INCOMPATIBLE, 'Can\'t be used together with "${pair.a}".', true);
    }
    if (gameVersion != '') for (mod in enabled)
    {
      final rule:Null<String> = mod.metadata?.get('game');
      if (rule == null || polymod.util.VersionUtil.match(gameVersion, polymod.util.VersionUtil.coerceRule(rule))) continue;
      add(mod.id, GAME_VERSION, 'Was made for version $rule of the game, and this one is $gameVersion.', true);
    }
    return result;
  }

  public static function summary(modId:String):String
  {
    return [for (problem in of(modId)) problem.message].join('\n').trim();
  }
}
