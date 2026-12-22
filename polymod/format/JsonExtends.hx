package polymod.format;

import haxe.io.Path;

using StringTools;

class JsonExtends
{
  public static final KEY:String = "$extends";

  public static function mayExtend(text:Null<String>, path:String):Bool
  {
    return text != null && text.indexOf(KEY) != -1 && path.toLowerCase().endsWith('.json');
  }

  public static function parentsOf(text:String, path:String):Array<String>
  {
    final data:Dynamic = JsonTolerant.tryParse(text);
    if (!JsonMerge.isObject(data)) return [];
    final value:Dynamic = Reflect.field(data, KEY);
    if (value == null) return [];
    final names:Array<Dynamic> = Std.isOfType(value, Array) ? value : [value];
    return [for (name in names) if (Std.isOfType(name, String)) resolvePath(name, path)];
  }

  public static function resolvePath(name:String, path:String):String
  {
    var target:String = name.trim().replace('\\', '/');
    if (target.startsWith('./') || target.startsWith('../')) target = Path.normalize(Path.join([Path.directory(path), target]));
    else if (target.indexOf('/') == -1) target = Path.join([Path.directory(path), target]);
    if (target.startsWith('assets/')) target = target.substr('assets/'.length);
    return target.toLowerCase().endsWith('.json') ? target : '$target.json';
  }

  public static function apply(text:String, path:String, read:String->Null<String>, merge:(base:String, patch:String) -> String):String
  {
    final parents:Array<String> = parentsOf(text, path);
    final data:Dynamic = JsonTolerant.tryParse(text);
    if (parents.length == 0 || data == null) return text;
    Reflect.deleteField(data, KEY);

    var result:Null<String> = null;
    for (parent in parents)
    {
      final parentText:Null<String> = read(parent);
      if (parentText == null) continue;
      result = result == null ? parentText : merge(result, parentText);
    }
    final own:String = haxe.Json.stringify(data);
    return result == null ? own : merge(result, own);
  }
}
