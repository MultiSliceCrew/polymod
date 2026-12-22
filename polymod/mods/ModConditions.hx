package polymod.mods;

import polymod.util.VersionUtil;
import thx.semver.Version;
import thx.semver.VersionRule;

using StringTools;

typedef ModConditionTester = (target:String, op:String, value:String, modId:Null<String>) -> Bool;

class ModConditions
{
  static final testers:Map<String, ModConditionTester> = [];

  static final ATOM:EReg = ~/^([A-Za-z_][A-Za-z0-9_]*)\s*(?::\s*([^<>=!]+?))?\s*(?:(>=|<=|==|!=|=|<|>)\s*(.+))?$/;

  public static function register(kind:String, tester:ModConditionTester):Void
  {
    testers.set(kind.toLowerCase(), tester);
  }

  public static function unregister(kind:String):Bool
  {
    return testers.remove(kind.toLowerCase());
  }

  public static function kinds():Array<String>
  {
    final result:Array<String> = ['mod', 'setting', 'variant', 'platform'];
    for (kind in testers.keys())
      if (!result.contains(kind)) result.push(kind);
    return result;
  }

  public static function check(condition:Dynamic, ?modId:String):Bool
  {
    if (condition == null) return true;
    if (Std.isOfType(condition, Bool)) return condition;
    if (Std.isOfType(condition, Array))
    {
      for (part in (condition : Array<Dynamic>))
        if (!check(part, modId)) return false;
      return true;
    }
    if (Std.isOfType(condition, String)) return new ConditionReader(condition, atom -> checkAtom(atom, modId)).read();
    if (Reflect.isObject(condition))
    {
      if (Reflect.hasField(condition, 'not')) return !check(Reflect.field(condition, 'not'), modId);
      final all:Dynamic = Reflect.field(condition, 'all');
      if (all != null && !check(all, modId)) return false;
      final any:Dynamic = Reflect.field(condition, 'any');
      if (Std.isOfType(any, Array))
      {
        for (part in (any : Array<Dynamic>))
          if (check(part, modId)) return true;
        return false;
      }
      return true;
    }
    throw 'A condition can not be $condition';
  }

  static function checkAtom(atom:String, modId:Null<String>):Bool
  {
    if (!ATOM.match(atom)) throw 'Could not read the condition "$atom"';
    final kind:String = ATOM.matched(1).toLowerCase();
    final target:String = (ATOM.matched(2) ?? '').trim();
    final op:String = ATOM.matched(3) == '=' ? '==' : (ATOM.matched(3) ?? '');
    final value:String = (ATOM.matched(4) ?? '').trim();

    final tester:Null<ModConditionTester> = testers.get(kind);
    if (tester != null) return tester(target, op, value, modId);

    return switch (kind)
    {
      case 'true': true;
      case 'false': false;
      case 'mod': checkMod(target, op, value);
      case 'setting': checkSetting(target, op, value, modId);
      case 'variant' | 'platform': PolymodConfig.variants.contains(target.toLowerCase());
      default: throw 'There is no condition called "$kind", use one of: ${kinds().join(', ')}';
    }
  }

  static function checkMod(target:String, op:String, value:String):Bool
  {
    final meta = Polymod.getModMetadata(target);
    if (meta == null) return op == '!=';
    if (op == '') return true;
    return compareVersions(meta.modVersion.toString(), op, value);
  }

  static function checkSetting(target:String, op:String, value:String, modId:Null<String>):Bool
  {
    final slash:Int = target.indexOf('/');
    final owner:Null<String> = slash > 0 ? target.substr(0, slash) : modId;
    final id:String = slash > 0 ? target.substr(slash + 1) : target;
    if (owner == null || ModSettings.definition(owner, id) == null) return false;
    return compare(ModSettings.get(owner, id), op, value);
  }

  public static function compareVersions(version:String, op:String, value:String):Bool
  {
    final found:Version = VersionUtil.coerce(version, '0.0.0');
    final wanted:Version = VersionUtil.coerce(value, '0.0.0');
    final same:Bool = VersionUtil.match(found, ('=' + wanted.toString() : VersionRule));
    return switch (op)
    {
      case '==': same;
      case '!=': !same;
      case '>=': found >= wanted;
      case '<=': !(found > wanted);
      case '>': found > wanted;
      case '<': !(found >= wanted);
      default: true;
    }
  }

  public static function compare(found:Dynamic, op:String, value:String):Bool
  {
    if (op == '')
    {
      if (Std.isOfType(found, Bool)) return found;
      if (Std.isOfType(found, Float)) return (found : Float) != 0;
      return found != null && Std.string(found).length > 0;
    }
    final text:String = found == null ? '' : Std.string(found);
    if (op == '==') return text.toLowerCase() == unquote(value).toLowerCase() || sameNumber(text, value);
    if (op == '!=') return !compare(found, '==', value);
    final left:Float = Std.parseFloat(text), right:Float = Std.parseFloat(value);
    if (Math.isNaN(left) || Math.isNaN(right)) return false;
    return switch (op)
    {
      case '>=': left >= right;
      case '<=': left <= right;
      case '>': left > right;
      case '<': left < right;
      default: false;
    }
  }

  static function sameNumber(a:String, b:String):Bool
  {
    final left:Float = Std.parseFloat(a), right:Float = Std.parseFloat(b);
    return !Math.isNaN(left) && !Math.isNaN(right) && left == right && NUMBER.match(a.trim()) && NUMBER.match(b.trim());
  }

  static final NUMBER:EReg = ~/^-?[0-9]*\.?[0-9]+$/;

  static function unquote(value:String):String
  {
    if (value.length < 2) return value;
    final first:String = value.charAt(0);
    return (first == '"' || first == "'") && value.endsWith(first) ? value.substr(1, value.length - 2) : value;
  }
}

private class ConditionReader
{
  final text:String;
  final test:String->Bool;
  var at:Int = 0;

  public function new(text:String, test:String->Bool)
  {
    this.text = text;
    this.test = test;
  }

  public function read():Bool
  {
    final result:Bool = readAny();
    skip();
    if (at < text.length) throw 'Could not read "${text.substr(at)}" in the condition "$text"';
    return result;
  }

  function readAny():Bool
  {
    var result:Bool = readAll();
    while (accept('|'))
    {
      final next:Bool = readAll();
      result = result || next;
    }
    return result;
  }

  function readAll():Bool
  {
    var result:Bool = readOne();
    while (accept('&') || accept(','))
    {
      final next:Bool = readOne();
      result = result && next;
    }
    return result;
  }

  function readOne():Bool
  {
    skip();
    if (at < text.length && text.charAt(at) == '!')
    {
      at++;
      return !readOne();
    }
    if (at < text.length && text.charAt(at) == '(')
    {
      at++;
      final result:Bool = readAny();
      skip();
      if (text.charAt(at) != ')') throw 'A ")" is missing in the condition "$text"';
      at++;
      return result;
    }
    final start:Int = at;
    while (at < text.length && !['&', '|', ',', '(', ')'].contains(text.charAt(at)))
      at++;
    final atom:String = text.substring(start, at).trim();
    if (atom.length == 0) throw 'Something is missing in the condition "$text"';
    return test(atom);
  }

  function accept(symbol:String):Bool
  {
    skip();
    if (text.charAt(at) != symbol || at >= text.length) return false;
    at++;
    if (text.charAt(at) == symbol) at++;
    return true;
  }

  function skip():Void
  {
    while (at < text.length && text.isSpace(at))
      at++;
  }
}
