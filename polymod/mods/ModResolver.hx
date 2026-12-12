package polymod.mods;

import polymod.Polymod.ModMetadata;

enum abstract ModPlanProblemKind(String) to String
{
  var MISSING = 'missing';
  var WRONG_VERSION = 'wrongVersion';
  var INCOMPATIBLE = 'incompatible';
  var CYCLE = 'cycle';
}

typedef ModPlanProblem =
{
  var kind:ModPlanProblemKind;
  var mod:String;
  var other:String;
  var rule:String;
  var found:String;
}

typedef ModPlan =
{
  var enabled:Array<String>;
  var added:Array<String>;
  var removed:Array<String>;
  var problems:Array<ModPlanProblem>;
  var ok:Bool;
}

class ModResolver
{
  /**
   * Plans turning a mod on: its required dependencies that are installed are turned on too, mods it can't work with are turned off when
   * `replaceIncompatible` is true, and the result is put in load order.
   */
  public static function enable(modId:String, enabledIds:Array<String>, available:Array<ModMetadata>, replaceIncompatible:Bool = true):ModPlan
  {
    final byId:Map<String, ModMetadata> = index(available);
    final before:Array<String> = known(enabledIds, byId);
    final active:Array<String> = before.copy();
    final problems:Array<ModPlanProblem> = [];
    final removed:Array<String> = [];

    if (!byId.exists(modId))
    {
      problems.push(problem(MISSING, modId, modId));
      return finish(before, active, removed, problems, byId);
    }

    final wanted:Array<String> = [modId];
    pullDependencies(modId, byId, wanted, problems);
    for (id in wanted)
      if (!active.contains(id)) active.push(id);

    for (id in wanted)
    {
      final mod:ModMetadata = byId.get(id);
      for (other in active.copy())
      {
        if (other == id || wanted.contains(other)) continue;
        if (!conflicts(mod, byId.get(other))) continue;
        if (replaceIncompatible)
          removeWithDependents(other, active, removed, byId);
        else
          problems.push(problem(INCOMPATIBLE, id, other));
      }
    }

    return finish(before, active, removed, problems, byId);
  }

  /**
   * Plans turning a mod off. With `cascade`, the mods that need it are turned off as well.
   */
  public static function disable(modId:String, enabledIds:Array<String>, available:Array<ModMetadata>, cascade:Bool = true):ModPlan
  {
    final byId:Map<String, ModMetadata> = index(available);
    final before:Array<String> = known(enabledIds, byId);
    final active:Array<String> = before.copy();
    final removed:Array<String> = [];
    final problems:Array<ModPlanProblem> = [];

    if (cascade)
    {
      removeWithDependents(modId, active, removed, byId);
    }
    else if (active.remove(modId))
    {
      removed.push(modId);
      for (id in active)
        if (ModDependencyGraph.required(byId.get(id)).contains(modId)) problems.push(problem(MISSING, id, modId, rule(byId.get(id), modId), version(byId.get(modId))));
    }

    return finish(before, active, removed, problems, byId);
  }

  /**
   * Plans a fix for the current list: installed dependencies are turned on, mods whose dependencies can't be met are turned off,
   * and of two mods that can't work together the one loaded later is turned off.
   */
  public static function repair(enabledIds:Array<String>, available:Array<ModMetadata>):ModPlan
  {
    final byId:Map<String, ModMetadata> = index(available);
    final before:Array<String> = known(enabledIds, byId);
    final active:Array<String> = before.copy();
    final removed:Array<String> = [];
    final problems:Array<ModPlanProblem> = [];

    for (id in before)
    {
      if (!active.contains(id)) continue;
      final pulled:Array<String> = [];
      final unmet:Array<ModPlanProblem> = [];
      pullDependencies(id, byId, pulled, unmet);
      if (unmet.length > 0)
      {
        for (entry in unmet)
          problems.push(entry);
        removeWithDependents(id, active, removed, byId);
        continue;
      }
      for (dependency in pulled)
        if (!active.contains(dependency)) active.push(dependency);
    }

    final ordered:Array<String> = ModLoadOrder.sortIds(active, available);
    for (i in 0...ordered.length)
    {
      final id:String = ordered[i];
      if (!active.contains(id)) continue;
      for (j in (i + 1)...ordered.length)
      {
        final other:String = ordered[j];
        if (!active.contains(other) || !conflicts(byId.get(id), byId.get(other))) continue;
        problems.push(problem(INCOMPATIBLE, id, other));
        removeWithDependents(other, active, removed, byId);
      }
    }

    pruneOrphans(before, active, byId);
    final plan:ModPlan = finish(before, active, removed, problems, byId);
    plan.ok = [for (entry in plan.problems) if (entry.kind == CYCLE) entry].length == 0;
    return plan;
  }

  /**
   * The full list of mods that would be on after turning on `modId`, without changing anything.
   */
  public static function requiredFor(modId:String, available:Array<ModMetadata>):Array<String>
  {
    final byId:Map<String, ModMetadata> = index(available);
    final wanted:Array<String> = [modId];
    pullDependencies(modId, byId, wanted, []);
    return ModLoadOrder.sortIds(wanted, available);
  }

  public static function describe(plan:ModPlan):String
  {
    final lines:Array<String> = [];
    if (plan.added.length > 0) lines.push('Turned on: ${plan.added.join(", ")}');
    if (plan.removed.length > 0) lines.push('Turned off: ${plan.removed.join(", ")}');
    for (entry in plan.problems)
    {
      lines.push(switch (entry.kind)
      {
        case MISSING: '"${entry.mod}" needs "${entry.other}"${entry.rule.length > 0 ? ' ' + entry.rule : ''}, which is not installed.';
        case WRONG_VERSION: '"${entry.mod}" needs "${entry.other}" ${entry.rule}, but ${entry.found} is installed.';
        case INCOMPATIBLE: '"${entry.mod}" and "${entry.other}" do not work together.';
        case CYCLE: 'These mods want to load around each other: ${entry.other}.';
      });
    }
    if (plan.enabled.length > 0) lines.push('Load order: ${plan.enabled.join(" > ")}');
    return lines.join('\n');
  }

  static function pullDependencies(modId:String, byId:Map<String, ModMetadata>, into:Array<String>, problems:Array<ModPlanProblem>):Void
  {
    final queue:Array<String> = [modId];
    final seen:Array<String> = [modId];
    while (queue.length > 0)
    {
      final current:Null<ModMetadata> = byId.get(queue.shift());
      if (current == null || current.dependencies == null) continue;
      for (dependency => versionRule in current.dependencies)
      {
        final target:Null<ModMetadata> = byId.get(dependency);
        final ruleText:String = versionRule == null ? '' : Std.string(versionRule);
        if (target == null)
        {
          problems.push(problem(MISSING, current.id, dependency, ruleText));
          continue;
        }
        if (versionRule != null && !target.isModCompatible(versionRule))
        {
          problems.push(problem(WRONG_VERSION, current.id, dependency, ruleText, version(target)));
          continue;
        }
        if (seen.contains(dependency)) continue;
        seen.push(dependency);
        if (!into.contains(dependency)) into.push(dependency);
        queue.push(dependency);
      }
    }
  }

  static function pruneOrphans(before:Array<String>, active:Array<String>, byId:Map<String, ModMetadata>):Void
  {
    var changed:Bool = true;
    while (changed)
    {
      changed = false;
      for (id in active.copy())
      {
        if (before.contains(id)) continue;
        var needed:Bool = false;
        for (other in active)
          if (other != id && ModDependencyGraph.required(byId.get(other)).contains(id)) needed = true;
        if (!needed)
        {
          active.remove(id);
          changed = true;
        }
      }
    }
  }

  static function removeWithDependents(modId:String, active:Array<String>, removed:Array<String>, byId:Map<String, ModMetadata>):Void
  {
    if (!active.contains(modId)) return;
    final activeMods:Array<ModMetadata> = [for (id in active) if (byId.exists(id)) byId.get(id)];
    for (id in [modId].concat(ModDependencyGraph.allDependents(modId, activeMods)))
    {
      if (active.remove(id) && !removed.contains(id)) removed.push(id);
    }
  }

  static function conflicts(a:Null<ModMetadata>, b:Null<ModMetadata>):Bool
  {
    if (a == null || b == null) return false;
    return (a.incompatible != null && a.incompatible.contains(b.id)) || (b.incompatible != null && b.incompatible.contains(a.id));
  }

  static function finish(before:Array<String>, active:Array<String>, removed:Array<String>, problems:Array<ModPlanProblem>,
      byId:Map<String, ModMetadata>):ModPlan
  {
    final mods:Array<ModMetadata> = [for (id in active) if (byId.exists(id)) byId.get(id)];
    final sorted = ModLoadOrder.sort(mods);
    for (cycle in sorted.cycles)
      problems.push({
        kind: CYCLE,
        mod: cycle.length > 0 ? cycle[0] : '',
        other: cycle.join(', '),
        rule: '',
        found: ''
      });
    final enabled:Array<String> = [for (mod in sorted.mods) mod.id];
    return {
      enabled: enabled,
      added: [for (id in enabled) if (!before.contains(id)) id],
      removed: [for (id in removed) if (before.contains(id)) id],
      problems: problems,
      ok: problems.length == 0
    };
  }

  static function problem(kind:ModPlanProblemKind, mod:String, other:String, rule:String = '', found:String = ''):ModPlanProblem
  {
    return {
      kind: kind,
      mod: mod,
      other: other,
      rule: rule,
      found: found
    };
  }

  static function rule(mod:Null<ModMetadata>, dependency:String):String
  {
    if (mod == null || mod.dependencies == null || !mod.dependencies.exists(dependency)) return '';
    final value = mod.dependencies.get(dependency);
    return value == null ? '' : Std.string(value);
  }

  static function version(mod:Null<ModMetadata>):String
  {
    return mod == null || mod.modVersion == null ? '' : Std.string(mod.modVersion);
  }

  static function index(mods:Array<ModMetadata>):Map<String, ModMetadata>
  {
    return [for (mod in mods ?? []) if (mod != null) mod.id => mod];
  }

  static function known(ids:Array<String>, byId:Map<String, ModMetadata>):Array<String>
  {
    final result:Array<String> = [];
    for (id in ids ?? [])
      if (byId.exists(id) && !result.contains(id)) result.push(id);
    return result;
  }
}
