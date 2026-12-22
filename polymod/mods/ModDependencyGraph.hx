package polymod.mods;

import polymod.Polymod;
import thx.semver.VersionRule;

enum ModDependencyIssue
{
  Missing(modId:String, dependency:String, rule:String);
  WrongVersion(modId:String, dependency:String, rule:String, found:String);
  LoadedAfter(modId:String, dependency:String);
  Cycle(mods:Array<String>);
}

class ModDependencyGraph
{
  public static function required(mod:ModMetadata):Array<String>
  {
    return mod == null || mod.dependencies == null ? [] : [for (id in mod.dependencies.keys()) id];
  }

  public static function optional(mod:ModMetadata):Array<String>
  {
    return mod == null || mod.optionalDependencies == null ? [] : [for (id in mod.optionalDependencies.keys()) id];
  }

  public static function dependents(modId:String, mods:Array<ModMetadata>, includeOptional:Bool = false):Array<String>
  {
    final result:Array<String> = [];
    for (mod in mods)
    {
      if (mod == null || mod.id == modId) continue;
      if (required(mod).contains(modId) || (includeOptional && optional(mod).contains(modId))) result.push(mod.id);
    }
    return result;
  }

  public static function allDependents(modId:String, mods:Array<ModMetadata>):Array<String>
  {
    final result:Array<String> = [];
    final queue:Array<String> = [modId];
    while (queue.length > 0)
    {
      final current:String = queue.shift();
      for (id in dependents(current, mods))
      {
        if (id == modId || result.contains(id)) continue;
        result.push(id);
        queue.push(id);
      }
    }
    return result;
  }

  public static function allRequired(modId:String, mods:Array<ModMetadata>):Array<String>
  {
    final byId:Map<String, ModMetadata> = index(mods);
    final result:Array<String> = [];
    final queue:Array<String> = [modId];
    while (queue.length > 0)
    {
      final current:Null<ModMetadata> = byId.get(queue.shift());
      if (current == null) continue;
      for (id in required(current))
      {
        if (id == modId || result.contains(id)) continue;
        result.push(id);
        queue.push(id);
      }
    }
    return result;
  }

  public static function check(enabled:Array<ModMetadata>):Array<ModDependencyIssue>
  {
    final issues:Array<ModDependencyIssue> = [];
    final byId:Map<String, ModMetadata> = index(enabled);
    final position:Map<String, Int> = [for (i in 0...enabled.length) if (enabled[i] != null) enabled[i].id => i];
    for (mod in enabled)
    {
      if (mod == null || mod.dependencies == null) continue;
      for (dependency => rule in mod.dependencies)
      {
        final target:Null<ModMetadata> = byId.get(dependency);
        if (target == null)
          issues.push(Missing(mod.id, dependency, ruleText(rule)));
        else if (!target.isModCompatible(rule))
          issues.push(WrongVersion(mod.id, dependency, ruleText(rule), Std.string(target.modVersion)));
        else if (position.get(dependency) > position.get(mod.id))
          issues.push(LoadedAfter(mod.id, dependency));
      }
    }
    final cycle:Null<Array<String>> = findCycle(enabled);
    if (cycle != null) issues.push(Cycle(cycle));
    return issues;
  }

  public static function missingFor(mod:ModMetadata, available:Array<ModMetadata>):Array<String>
  {
    final availableIds:Map<String, ModMetadata> = index(available);
    final result:Array<String> = [];
    for (id in allRequired(mod.id, available).concat(required(mod)))
      if (!availableIds.exists(id) && !result.contains(id)) result.push(id);
    return result;
  }

  public static function toEnable(mod:ModMetadata, enabled:Array<ModMetadata>, available:Array<ModMetadata>):Array<String>
  {
    final enabledIds:Array<String> = [for (item in enabled) if (item != null) item.id];
    final availableIds:Map<String, ModMetadata> = index(available);
    return [for (id in allRequired(mod.id, available)) if (availableIds.exists(id) && !enabledIds.contains(id)) id];
  }

  public static function order(mods:Array<ModMetadata>):Array<ModMetadata>
  {
    final byId:Map<String, ModMetadata> = index(mods);
    final result:Array<ModMetadata> = [];
    final visiting:Map<String, Bool> = [];
    final done:Map<String, Bool> = [];
    function visit(mod:ModMetadata):Void
    {
      if (done.exists(mod.id) || visiting.exists(mod.id)) return;
      visiting.set(mod.id, true);
      for (id in required(mod).concat(optional(mod)))
      {
        final dependency:Null<ModMetadata> = byId.get(id);
        if (dependency != null) visit(dependency);
      }
      visiting.remove(mod.id);
      done.set(mod.id, true);
      result.push(mod);
    }
    for (mod in mods)
      if (mod != null) visit(mod);
    return result;
  }

  public static function describe(issue:ModDependencyIssue):String
  {
    return switch (issue)
    {
      case Missing(modId, dependency, rule): '"$modId" needs "$dependency"${rule.length > 0 ? " " + rule : ""}, which is not enabled.';
      case WrongVersion(modId, dependency, rule, found): '"$modId" needs "$dependency" $rule, but version $found is enabled.';
      case LoadedAfter(modId, dependency): '"$modId" loads before its dependency "$dependency".';
      case Cycle(mods): 'These mods depend on each other: ${mods.join(" -> ")}.';
    }
  }

  public static function cycles(mods:Array<ModMetadata>):Array<Array<String>>
  {
    final needs:Map<String, Array<String>> = [for (mod in mods) if (mod != null) mod.id => allRequired(mod.id, mods)];
    final done:Map<String, Bool> = [];
    final result:Array<Array<String>> = [];
    for (mod in mods)
    {
      if (mod == null || done.exists(mod.id)) continue;
      final group:Array<ModMetadata> = [
        for (other in mods)
          if (other != null && other.id != mod.id && needs.get(mod.id).contains(other.id) && needs.get(other.id).contains(mod.id)) other
      ];
      if (group.length == 0) continue;
      group.unshift(mod);
      for (other in group) done.set(other.id, true);
      final ids:Array<String> = [for (other in group) other.id];
      final chain:Null<Array<String>> = findCycle(group);
      if (chain != null && chain.length - 1 == ids.length) result.push(chain.slice(0, chain.length - 1));
      else
        result.push(ids);
    }
    return result;
  }

  static function findCycle(mods:Array<ModMetadata>):Null<Array<String>>
  {
    final byId:Map<String, ModMetadata> = index(mods);
    final state:Map<String, Int> = [];
    final stack:Array<String> = [];
    var found:Null<Array<String>> = null;
    function visit(id:String):Void
    {
      if (found != null) return;
      final current:Int = state.exists(id) ? state.get(id) : 0;
      if (current == 2) return;
      if (current == 1)
      {
        final start:Int = stack.indexOf(id);
        found = stack.slice(start).concat([id]);
        return;
      }
      state.set(id, 1);
      stack.push(id);
      final mod:Null<ModMetadata> = byId.get(id);
      if (mod != null) for (dependency in required(mod))
        if (byId.exists(dependency)) visit(dependency);
      stack.pop();
      state.set(id, 2);
    }
    for (mod in mods)
      if (mod != null) visit(mod.id);
    return found;
  }

  static function index(mods:Array<ModMetadata>):Map<String, ModMetadata>
  {
    final result:Map<String, ModMetadata> = [];
    if (mods != null) for (mod in mods)
      if (mod != null) result.set(mod.id, mod);
    return result;
  }

  static function ruleText(rule:Null<VersionRule>):String
  {
    return rule == null ? '' : Std.string(rule);
  }
}
