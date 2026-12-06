package polymod.mods;

import polymod.Polymod.ModMetadata;

typedef ModSortResult =
{
  var mods:Array<ModMetadata>;
  var moved:Bool;
  var cycles:Array<Array<String>>;
}

typedef ModMissingDependency =
{
  var mod:String;
  var dependency:String;
  var rule:String;
  var installed:Bool;
  var foundVersion:String;
}

typedef ModLoadReport =
{
  var order:Array<String>;
  var moved:Bool;
  var missing:Array<ModMissingDependency>;
  var wrongVersion:Array<ModMissingDependency>;
  var incompatible:Array<{a:String, b:String}>;
  var cycles:Array<Array<String>>;
  var toEnable:Array<String>;
}

class ModLoadOrder
{
  public static function sort(mods:Array<ModMetadata>):ModSortResult
  {
    var list:Array<ModMetadata> = [for (mod in mods) if (mod != null) mod];
    var index:Map<String, Int> = [for (i in 0...list.length) list[i].id => i];
    var after:Array<Array<Int>> = [for (_ in list) []];
    var incoming:Array<Int> = [for (_ in list) 0];

    function link(first:Int, second:Int):Void
    {
      if (first == second || after[first].contains(second)) return;
      after[first].push(second);
      incoming[second]++;
    }

    for (i in 0...list.length)
    {
      var mod = list[i];
      for (id in ModDependencyGraph.required(mod).concat(ModDependencyGraph.optional(mod)).concat(mod.loadAfter ?? []))
        if (index.exists(id)) link(index.get(id), i);
      for (id in mod.loadBefore ?? [])
        if (index.exists(id)) link(i, index.get(id));
    }

    var result:Array<ModMetadata> = [];
    var placed:Array<Bool> = [for (_ in list) false];
    var ready:Array<Int> = [for (i in 0...list.length) if (incoming[i] == 0) i];
    while (ready.length > 0)
    {
      ready.sort((a, b) -> a - b);
      var next:Int = ready.shift();
      placed[next] = true;
      result.push(list[next]);
      for (target in after[next])
      {
        incoming[target]--;
        if (incoming[target] == 0) ready.push(target);
      }
    }

    var cycles:Array<Array<String>> = [];
    var leftover:Array<String> = [for (i in 0...list.length) if (!placed[i]) list[i].id];
    if (leftover.length > 0)
    {
      cycles.push(leftover);
      for (i in 0...list.length)
        if (!placed[i]) result.push(list[i]);
    }

    var moved:Bool = false;
    for (i in 0...result.length)
      if (result[i] != list[i]) moved = true;
    return {mods: result, moved: moved, cycles: cycles};
  }

  public static function sortIds(ids:Array<String>, available:Array<ModMetadata>):Array<String>
  {
    var byId:Map<String, ModMetadata> = [for (mod in available) if (mod != null) mod.id => mod];
    var known:Array<ModMetadata> = [for (id in ids) if (byId.exists(id)) byId.get(id)];
    var sorted:Array<String> = [for (mod in sort(known).mods) mod.id];
    for (id in ids)
      if (!byId.exists(id)) sorted.push(id);
    return sorted;
  }

  public static function incompatiblePairs(mods:Array<ModMetadata>):Array<{a:String, b:String}>
  {
    var ids:Array<String> = [for (mod in mods) if (mod != null) mod.id];
    var result:Array<{a:String, b:String}> = [];
    for (mod in mods)
    {
      if (mod == null) continue;
      for (other in mod.incompatible ?? [])
      {
        if (!ids.contains(other)) continue;
        var exists:Bool = false;
        for (pair in result)
          if ((pair.a == mod.id && pair.b == other) || (pair.a == other && pair.b == mod.id)) exists = true;
        if (!exists) result.push({a: mod.id, b: other});
      }
    }
    return result;
  }

  public static function analyze(enabled:Array<ModMetadata>, ?available:Array<ModMetadata>):ModLoadReport
  {
    var installed:Map<String, ModMetadata> = [for (mod in (available ?? enabled)) if (mod != null) mod.id => mod];
    var active:Map<String, ModMetadata> = [for (mod in enabled) if (mod != null) mod.id => mod];
    var sorted = sort(enabled);
    var missing:Array<ModMissingDependency> = [];
    var wrong:Array<ModMissingDependency> = [];
    var toEnable:Array<String> = [];

    for (mod in enabled)
    {
      if (mod == null || mod.dependencies == null) continue;
      for (dependency => rule in mod.dependencies)
      {
        var ruleText:String = rule == null ? '' : Std.string(rule);
        var target:Null<ModMetadata> = active.get(dependency);
        if (target == null)
        {
          var other:Null<ModMetadata> = installed.get(dependency);
          missing.push({
            mod: mod.id,
            dependency: dependency,
            rule: ruleText,
            installed: other != null,
            foundVersion: other != null ? Std.string(other.modVersion) : ''
          });
          if (other != null && !toEnable.contains(dependency)) toEnable.push(dependency);
        }
        else if (rule != null && !target.isModCompatible(rule))
        {
          wrong.push({
            mod: mod.id,
            dependency: dependency,
            rule: ruleText,
            installed: true,
            foundVersion: Std.string(target.modVersion)
          });
        }
      }
    }

    return {
      order: [for (mod in sorted.mods) mod.id],
      moved: sorted.moved,
      missing: missing,
      wrongVersion: wrong,
      incompatible: incompatiblePairs(enabled),
      cycles: sorted.cycles,
      toEnable: toEnable
    };
  }

  public static function hasProblems(report:ModLoadReport):Bool
  {
    return report.missing.length > 0 || report.wrongVersion.length > 0 || report.incompatible.length > 0 || report.cycles.length > 0;
  }

  public static function summary(report:ModLoadReport):String
  {
    var lines:Array<String> = [];
    for (entry in report.missing)
      lines.push('"${entry.mod}" needs "${entry.dependency}"${entry.rule.length > 0 ? ' ' + entry.rule : ''}' + (entry.installed ? ', which is installed but turned off.' : ', which is not installed.'));
    for (entry in report.wrongVersion)
      lines.push('"${entry.mod}" needs "${entry.dependency}" ${entry.rule}, but ${entry.foundVersion} is installed.');
    for (pair in report.incompatible)
      lines.push('"${pair.a}" and "${pair.b}" do not work together.');
    for (cycle in report.cycles)
      lines.push('These mods want to load around each other: ${cycle.join(", ")}.');
    if (report.moved) lines.push('Load order: ${report.order.join(" > ")}');
    return lines.length == 0 ? 'No load order problems.' : lines.join('\n');
  }
}
