package polymod.mods;

import polymod.format.JsonMerge;
import polymod.format.JsonTolerant;
import polymod.hscript.ScriptRunner.Script;
import polymod.hscript._internal.Printer;

using StringTools;

typedef ModRuleAction = (value:Dynamic, args:ModRuleArgs) -> Void;

class ModRules
{
  public static var enabled:Bool = true;

  public static var allow:Null<(owner:Null<String>) -> Bool> = null;

  public static final variables:Map<String, Dynamic> = [];

  static final actions:Map<String, ModRuleAction> = [];

  static final rules:Map<String, Array<ModRule>> = [];

  static final waiting:Array<WaitingActions> = [];

  static final startValues:Map<String, Dynamic> = [];

  static var globals:Null<Void->Map<String, Dynamic>> = null;

  public static function action(name:String, run:ModRuleAction):Void
  {
    actions.set(name.toLowerCase(), run);
  }

  public static function hasAction(name:String):Bool
  {
    return actions.exists(name.toLowerCase()) || BUILT_IN.contains(name.toLowerCase());
  }

  public static function actionNames():Array<String>
  {
    final result:Array<String> = BUILT_IN.copy();
    for (name in actions.keys())
      if (!result.contains(name)) result.push(name);
    result.sort(Reflect.compare);
    return result;
  }

  static final BUILT_IN:Array<String> = ['set', 'add', 'toggle', 'wait', 'emit', 'pick', 'stop'];

  public static function setGlobals(provider:Null<Void->Map<String, Dynamic>>):Void
  {
    globals = provider;
  }

  public static function clear():Void
  {
    rules.clear();
    waiting.resize(0);
    variables.clear();
    startValues.clear();
  }

  public static function restart():Void
  {
    waiting.resize(0);
    variables.clear();
    for (name => value in startValues)
      variables.set(name, value);
    for (list in rules)
      for (rule in list) rule.restart();
  }

  public static function count(?event:String):Int
  {
    if (event != null) return rules.get(event.toLowerCase())?.length ?? 0;
    final seen:Array<ModRule> = [];
    for (list in rules)
      for (rule in list)
        if (!seen.contains(rule)) seen.push(rule);
    return seen.length;
  }

  public static function events():Array<String>
  {
    return [for (event in rules.keys()) event];
  }

  public static function load(text:String, origin:String = 'rules', ?owner:String):Int
  {
    final data:Dynamic = JsonTolerant.tryParse(text);
    if (data == null)
    {
      Polymod.warning(SCRIPT_PARSE_FAILED, '$origin is not valid JSON.');
      return 0;
    }

    final list:Dynamic = Std.isOfType(data, Array) ? data : (Reflect.field(data, 'rules') ?? (Reflect.hasField(data, 'on') ? [data] : null));
    if (JsonMerge.isObject(data))
    {
      final vars:Dynamic = Reflect.field(data, 'vars');
      if (JsonMerge.isObject(vars)) for (name in Reflect.fields(vars))
      {
        startValues.set(name, Reflect.field(vars, name));
        variables.set(name, Reflect.field(vars, name));
      }
    }
    if (!Std.isOfType(list, Array)) return 0;

    final where:Dynamic = JsonMerge.isObject(data) && list != data && !Reflect.hasField(data, 'on') ? Reflect.field(data, 'where') : null;
    var loaded:Int = 0;
    final entries:Array<Dynamic> = list;
    for (i in 0...entries.length)
    {
      final place:String = entries.length > 1 ? '$origin, rule ${i + 1}' : origin;
      try
      {
        final rule:ModRule = new ModRule(entries[i], where, place, owner);
        for (problem in rule.problems())
          Polymod.warning(SCRIPT_PARSE_FAILED, '$place: $problem');
        for (event in rule.events)
        {
          if (!rules.exists(event)) rules.set(event, []);
          rules.get(event).push(rule);
        }
        loaded++;
      }
      catch (e:Dynamic)
      {
        Polymod.warning(SCRIPT_PARSE_FAILED, '$place: ${describe(e)}');
      }
    }
    return loaded;
  }

  static var depth:Int = 0;

  public static function fire(event:String, ?value:Dynamic, ?values:Dynamic):Int
  {
    if (!enabled) return 0;
    final list:Null<Array<ModRule>> = rules.get(event.toLowerCase());
    if (list == null) return 0;
    if (depth > 32)
    {
      Polymod.warning(SCRIPT_RUNTIME_EXCEPTION, 'The rules for "$event" keep starting each other, so they were stopped.');
      return 0;
    }

    depth++;
    var ran:Int = 0;
    for (rule in list.copy())
    {
      if (rule.broken || (allow != null && !allow(rule.owner))) continue;
      final args:ModRuleArgs = new ModRuleArgs(event, value, values, globals);
      try
      {
        if (!rule.accepts(args)) continue;
        ran++;
        run(rule.steps, args, rule);
      }
      catch (e:Dynamic)
      {
        rule.fail(describe(e));
      }
    }
    depth--;
    return ran;
  }

  public static function update(elapsed:Float):Void
  {
    if (waiting.length == 0) return;
    final ready:Array<WaitingActions> = [];
    var i:Int = 0;
    while (i < waiting.length)
    {
      final entry:WaitingActions = waiting[i];
      entry.time -= elapsed;
      if (entry.time <= 0)
      {
        ready.push(entry);
        waiting.splice(i, 1);
      }
      else
        i++;
    }
    for (entry in ready)
    {
      try
      {
        run(entry.steps, entry.args, entry.rule);
      }
      catch (e:Dynamic)
      {
        entry.rule.fail(describe(e));
      }
    }
  }

  @:allow(polymod.mods.ModRule)
  static function run(steps:Array<Dynamic>, args:ModRuleArgs, rule:ModRule):Void
  {
    for (i in 0...steps.length)
    {
      final step:Dynamic = steps[i];
      if (Std.isOfType(step, Array))
      {
        run(step, args, rule);
        continue;
      }
      final found = readStep(step);
      if (found == null) throw 'No action was found in ${haxe.Json.stringify(step)}';
      args.step = JsonMerge.isObject(step) ? step : {};
      if (JsonMerge.isObject(step) && Reflect.hasField(step, 'if') && !args.test(Std.string(Reflect.field(step, 'if')))) continue;
      final value:Dynamic = args.resolve(found.value);
      switch (found.name)
      {
        case 'wait':
          waiting.push({time: args.toFloat(value, 0), steps: steps.slice(i + 1), args: args, rule: rule});
          return;
        case 'stop':
          return;
        case 'set':
          variables.set(Std.string(value), args.get('to'));
        case 'add':
          final name:String = Std.string(value);
          variables.set(name, args.toFloat(variables.get(name), 0) + args.float('by', 1));
        case 'toggle':
          final name:String = Std.string(value);
          variables.set(name, variables.get(name) != true);
        case 'emit':
          final event:String = Std.string(value);
          fire(event, args.get('value'), args.get('with') ?? args.values);
          polymod.hscript.ScriptEvents.emit(event, [args.get('value')]);
        case 'pick':
          final options:Array<Dynamic> = Std.isOfType(value, Array) ? value : [value];
          if (options.length > 0) run([options[Std.random(options.length)]], args, rule);
        default:
          actions.get(found.name)(value, args);
      }
    }
  }

  static function readStep(step:Dynamic):Null<{name:String, value:Dynamic}>
  {
    if (Std.isOfType(step, String))
    {
      final text:String = (step : String).trim();
      final space:Int = text.indexOf(' ');
      final name:String = (space == -1 ? text : text.substr(0, space)).toLowerCase();
      return hasAction(name) ? {name: name, value: space == -1 ? null : text.substr(space + 1).trim()} : null;
    }
    if (!JsonMerge.isObject(step)) return null;
    final named:Dynamic = Reflect.field(step, 'action');
    if (Std.isOfType(named, String)) return hasAction(named) ? {name: (named : String).toLowerCase(), value: Reflect.field(step, 'value')} : null;
    final names:Array<String> = actionsIn(step);
    return names.length == 0 ? null : {name: names[0].toLowerCase(), value: Reflect.field(step, names[0])};
  }

  static function actionsIn(step:Dynamic):Array<String>
  {
    final result:Array<String> = Reflect.fields(step).filter(hasAction);
    result.sort(Reflect.compare);
    return result;
  }

  @:allow(polymod.mods.ModRule)
  static function stepProblems(steps:Array<Dynamic>):Array<String>
  {
    final result:Array<String> = [];
    for (step in steps)
    {
      if (Std.isOfType(step, Array))
      {
        for (problem in stepProblems(step)) result.push(problem);
        continue;
      }
      if (readStep(step) != null)
      {
        final several:Array<String> = JsonMerge.isObject(step) && !Std.isOfType(step.action, String) ? actionsIn(step) : [];
        if (several.length > 1) result.push('${haxe.Json.stringify(step)} has more than one action (${several.join(', ')}), make a step for each one');
        continue;
      }
      final names:Array<String> = Std.isOfType(step, String) ? [(step : String).trim().split(' ')[0]] : (JsonMerge.isObject(step) ? (Std.isOfType(step.action, String) ? [step.action] : Reflect.fields(step)) : []);
      final close:Null<String> = names.length > 0 ? closest(names[0], actionNames()) : null;
      result.push('there is no action in ${haxe.Json.stringify(step)}' + (close != null ? ', did you mean "$close"?' : ''));
    }
    return result;
  }

  static function closest(name:String, options:Array<String>):Null<String>
  {
    var best:Null<String> = null;
    var bestDistance:Int = 3;
    for (option in options)
    {
      final distance:Int = distanceOf(name.toLowerCase(), option);
      if (distance < bestDistance)
      {
        bestDistance = distance;
        best = option;
      }
    }
    return best;
  }

  static function distanceOf(a:String, b:String):Int
  {
    var row:Array<Int> = [for (i in 0...b.length + 1) i];
    for (i in 0...a.length)
    {
      final next:Array<Int> = [i + 1];
      for (j in 0...b.length)
      {
        final change:Int = row[j] + (a.charAt(i) == b.charAt(j) ? 0 : 1);
        next.push(Std.int(Math.min(change, Math.min(row[j + 1] + 1, next[j] + 1))));
      }
      row = next;
    }
    return row[b.length];
  }

  @:allow(polymod.mods.ModRule, polymod.mods.ModRuleArgs)
  static function describe(error:Dynamic):String
  {
    if (Std.isOfType(error, polymod.hscript._internal.Expr.Error)) return Printer.errorToString(error);
    return Std.string(error);
  }
}

private typedef WaitingActions =
{
  var time:Float;
  var steps:Array<Dynamic>;
  var args:ModRuleArgs;
  var rule:ModRule;
}

class ModRuleArgs
{
  public final event:String;
  public final value:Dynamic;
  public final values:Dynamic;
  public var step:Dynamic = {};

  final globals:Null<Void->Map<String, Dynamic>>;

  static final compiled:Map<String, Script> = [];

  public function new(event:String, value:Dynamic, values:Dynamic, globals:Null<Void->Map<String, Dynamic>>)
  {
    this.event = event;
    this.value = value;
    this.values = values ?? {};
    this.globals = globals;
  }

  public function get(name:String, ?fallback:Dynamic):Dynamic
  {
    final found:Dynamic = Reflect.field(step, name);
    return found == null ? fallback : resolve(found);
  }

  public function has(name:String):Bool
  {
    return Reflect.field(step, name) != null;
  }

  public function float(name:String, fallback:Float):Float
  {
    return toFloat(get(name), fallback);
  }

  public function string(name:String, ?fallback:String):Null<String>
  {
    final found:Dynamic = get(name);
    return found == null ? fallback : Std.string(found);
  }

  public function bool(name:String, fallback:Bool = false):Bool
  {
    final found:Dynamic = get(name);
    if (found == null) return fallback;
    return found == true || Std.string(found).toLowerCase() == 'true' || found == 1;
  }

  public function toFloat(value:Dynamic, fallback:Float):Float
  {
    if (Std.isOfType(value, Float)) return value;
    if (value == null) return fallback;
    final number:Float = Std.parseFloat(Std.string(value));
    return Math.isNaN(number) ? fallback : number;
  }

  public function resolve(value:Dynamic):Dynamic
  {
    if (Std.isOfType(value, String))
    {
      final text:String = value;
      if (text.startsWith('=')) return evaluate(text.substr(1));
      if (text.indexOf('{') == -1) return text;
      return ~/\{([^{}]+)\}/g.map(text, match -> Std.string(evaluate(match.matched(1))));
    }
    return value;
  }

  public function test(expression:String):Bool
  {
    final result:Dynamic = evaluate(expression);
    return result == true || (Std.isOfType(result, Float) && (result : Float) != 0);
  }

  public function evaluate(expression:String):Dynamic
  {
    var script:Null<Script> = compiled.get(expression);
    if (script == null)
    {
      script = new Script(expression, 'rule');
      compiled.set(expression, script);
    }
    final scope:Map<String, Dynamic> = script.interp.variables;
    if (globals != null) for (name => found in globals()) scope.set(name, found);
    for (name => found in ModRules.variables)
      scope.set(name, found);
    for (name in Reflect.fields(values))
      scope.set(name, Reflect.field(values, name));
    scope.set('value', value);
    scope.set('event', event);

    var failure:Null<String> = null;
    script.interp.onError = (error, _, _) -> failure = ModRules.describe(error);
    final result:Dynamic = script.execute().script_result;
    if (failure != null) throw 'in "$expression": $failure';
    return result;
  }
}

class ModRule
{
  public final events:Array<String>;
  public final steps:Array<Dynamic>;
  public final origin:String;
  public final owner:Null<String>;
  public var broken(default, null):Bool = false;

  final every:Int;
  final offset:Int;
  final at:Null<Array<Dynamic>>;
  final from:Null<Float>;
  final to:Null<Float>;
  final where:Array<Dynamic>;
  final condition:Null<String>;
  final needs:Dynamic;
  final once:Bool;
  final limit:Int;
  final chance:Float;
  var runs:Int = 0;

  public function new(data:Dynamic, where:Dynamic, origin:String, ?owner:String)
  {
    if (!JsonMerge.isObject(data)) throw 'a rule has to be an object';
    this.origin = origin;
    this.owner = owner;

    final on:Dynamic = Reflect.field(data, 'on');
    if (on == null) throw '"on" is missing, it says when the rule runs';
    events = [for (name in (Std.isOfType(on, Array) ? (on : Array<Dynamic>) : [on])) Std.string(name).toLowerCase()];

    final what:Dynamic = Reflect.field(data, 'do');
    if (what == null) throw '"do" is missing, it says what the rule does';
    steps = Std.isOfType(what, Array) ? what : [what];

    every = Std.int(number(data, 'every', 0));
    offset = Std.int(number(data, 'offset', 0));
    final places:Dynamic = Reflect.field(data, 'at');
    at = places == null ? null : (Std.isOfType(places, Array) ? places : [places]);
    from = Reflect.hasField(data, 'from') ? number(data, 'from', 0) : null;
    to = Reflect.hasField(data, 'to') ? number(data, 'to', 0) : null;
    this.where = [for (filter in [where, Reflect.field(data, 'where')]) if (JsonMerge.isObject(filter)) filter];
    final test:Dynamic = Reflect.field(data, 'if');
    condition = test == null ? null : Std.string(test);
    needs = Reflect.field(data, 'needs');
    once = Reflect.field(data, 'once') == true;
    limit = Std.int(number(data, 'limit', 0));
    chance = number(data, 'chance', 100);
    if (condition != null) new Script(condition, origin);
  }

  static function number(data:Dynamic, name:String, fallback:Float):Float
  {
    final value:Dynamic = Reflect.field(data, name);
    if (value == null) return fallback;
    final found:Float = Std.isOfType(value, Float) ? value : Std.parseFloat(Std.string(value));
    if (Math.isNaN(found)) throw '"$name" should be a number';
    return found;
  }

  public function problems():Array<String>
  {
    return ModRules.stepProblems(steps);
  }

  public function restart():Void
  {
    runs = 0;
    broken = false;
  }

  public function accepts(args:ModRuleArgs):Bool
  {
    if (once && runs > 0) return false;
    if (limit > 0 && runs >= limit) return false;

    final position:Null<Float> = Std.isOfType(args.value, Float) ? args.value : null;
    if (at != null)
    {
      var found:Bool = false;
      for (place in at)
        if (JsonMerge.equals(place, args.value) || Std.string(place) == Std.string(args.value)) found = true;
      if (!found) return false;
    }
    if (from != null && (position == null || position < from)) return false;
    if (to != null && (position == null || position > to)) return false;
    if (every > 0)
    {
      if (position == null) return false;
      final step:Int = Std.int(position) - offset;
      if (step < 0 || step % every != 0) return false;
    }
    for (filter in where)
      if (!matches(filter, args)) return false;
    if (needs != null && !ModConditions.check(needs, owner)) return false;
    if (condition != null && !args.test(condition)) return false;
    if (chance < 100 && Math.random() * 100 >= chance) return false;
    runs++;
    return true;
  }

  function matches(filter:Dynamic, args:ModRuleArgs):Bool
  {
    for (name in Reflect.fields(filter))
    {
      final wanted:Dynamic = Reflect.field(filter, name);
      final found:String = Std.string(args.evaluate(name)).toLowerCase();
      final options:Array<Dynamic> = Std.isOfType(wanted, Array) ? wanted : [wanted];
      if (!Lambda.exists(options, option -> Std.string(option).toLowerCase() == found)) return false;
    }
    return true;
  }

  public function fail(message:String):Void
  {
    broken = true;
    Polymod.warning(SCRIPT_RUNTIME_EXCEPTION, '$origin was turned off: $message');
  }
}
