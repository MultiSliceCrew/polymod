package polymod.mods;

#if sys
import haxe.Json;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

class ModStrings
{
  public static var folders:Array<String> = ['_locale', 'locale', 'languages'];

  public static var fallbackLanguage:String = 'en';

  public static var language(default, set):String = 'en';

  static var dirs:Array<String> = [];

  static var tables:Map<String, Map<String, String>> = [];

  static var owners:Map<String, Map<String, String>> = [];

  static final PLACEHOLDER:EReg = ~/\{([A-Za-z0-9_.]+)\}/g;

  public static function load(modDirs:Array<String>, ?lang:String):Void
  {
    dirs = modDirs.copy();
    tables.clear();
    owners.clear();
    if (lang != null) language = lang;
  }

  public static function reload():Void
  {
    tables.clear();
    owners.clear();
  }

  public static function get(key:String, ?params:Dynamic, ?fallback:String):String
  {
    for (lang in chain(language))
    {
      final value:Null<String> = table(lang).get(key);
      if (value != null) return params != null ? format(value, params) : value;
    }
    final text:String = fallback ?? key;
    return params != null ? format(text, params) : text;
  }

  public static function has(key:String, ?lang:String):Bool
  {
    for (l in chain(lang ?? language))
      if (table(l).exists(key)) return true;
    return false;
  }

  public static function ownerOf(key:String, ?lang:String):Null<String>
  {
    for (l in chain(lang ?? language))
    {
      table(l);
      final owner:Null<String> = owners.get(l)?.get(key);
      if (owner != null) return owner;
    }
    return null;
  }

  public static function keys(?lang:String):Array<String>
  {
    final result:Array<String> = [for (key in table(lang ?? language).keys()) key];
    result.sort(Reflect.compare);
    return result;
  }

  public static function missing(lang:String, ?baseLang:String):Array<String>
  {
    final target:Map<String, String> = table(lang);
    final result:Array<String> = [for (key in table(baseLang ?? fallbackLanguage).keys()) if (!target.exists(key)) key];
    result.sort(Reflect.compare);
    return result;
  }

  public static function languages():Array<String>
  {
    final found:Array<String> = [];
    for (dir in dirs)
      for (folder in folders)
      {
        final path:String = Path.join([dir, folder]);
        if (!FileSystem.exists(path) || !FileSystem.isDirectory(path)) continue;
        for (file in FileSystem.readDirectory(path))
        {
          final ext:String = Path.extension(file).toLowerCase();
          if (ext != 'json' && ext != 'txt' && ext != 'properties') continue;
          final code:String = Path.withoutExtension(file);
          if (!found.contains(code)) found.push(code);
        }
      }
    found.sort(Reflect.compare);
    return found;
  }

  public static function format(text:String, params:Dynamic):String
  {
    return PLACEHOLDER.map(text, re ->
    {
      final name:String = re.matched(1);
      var value:Dynamic = params;
      for (part in name.split('.'))
      {
        if (value == null) break;
        value = Std.isOfType(value, Array) ? (cast value : Array<Dynamic>)[Std.parseInt(part) ?? -1] : Reflect.field(value, part);
      }
      return value != null ? Std.string(value) : re.matched(0);
    });
  }

  public static function chain(lang:String):Array<String>
  {
    final result:Array<String> = [];
    inline function add(code:String)
      if (code.length > 0 && !result.contains(code)) result.push(code);
    add(lang);
    final normalized:String = StringTools.replace(lang, '_', '-');
    add(normalized);
    final dash:Int = normalized.indexOf('-');
    if (dash > 0) add(normalized.substr(0, dash));
    add(fallbackLanguage);
    return result;
  }

  static function table(lang:String):Map<String, String>
  {
    final cached:Null<Map<String, String>> = tables.get(lang);
    if (cached != null) return cached;
    final result:Map<String, String> = [];
    final owner:Map<String, String> = [];
    for (dir in dirs)
    {
      final modId:String = Path.withoutDirectory(Path.removeTrailingSlashes(dir));
      for (folder in folders)
      {
        for (ext in ['json', 'txt', 'properties'])
        {
          final path:String = Path.join([dir, folder, '$lang.$ext']);
          if (!FileSystem.exists(path)) continue;
          try
          {
            final content:String = File.getContent(path);
            final parsed:Map<String, String> = ext == 'json' ? parseJson(content) : parseLines(content);
            for (key => value in parsed)
            {
              result.set(key, value);
              owner.set(key, modId);
            }
          }
          catch (_:Dynamic) {}
        }
      }
    }
    tables.set(lang, result);
    owners.set(lang, owner);
    return result;
  }

  public static function parseJson(content:String):Map<String, String>
  {
    final result:Map<String, String> = [];
    flatten(Json.parse(content), '', result);
    return result;
  }

  public static function parseLines(content:String):Map<String, String>
  {
    final result:Map<String, String> = [];
    for (rawLine in content.split('\n'))
    {
      final line:String = StringTools.trim(rawLine);
      if (line.length == 0 || StringTools.startsWith(line, '#') || StringTools.startsWith(line, '//')) continue;
      var split:Int = line.indexOf('=');
      if (split < 0) split = line.indexOf(':');
      if (split <= 0) continue;
      final value:String = StringTools.trim(line.substr(split + 1));
      result.set(StringTools.trim(line.substr(0, split)), StringTools.replace(value, '\\n', '\n'));
    }
    return result;
  }

  static function flatten(value:Dynamic, prefix:String, out:Map<String, String>):Void
  {
    if (value == null) return;
    if (Std.isOfType(value, String) || Std.isOfType(value, Float) || Std.isOfType(value, Bool))
    {
      if (prefix.length > 0) out.set(prefix, Std.string(value));
      return;
    }
    if (Std.isOfType(value, Array))
    {
      final list:Array<Dynamic> = cast value;
      if (list.length > 0 && list.filter(v -> Std.isOfType(v, String)).length == list.length)
      {
        if (prefix.length > 0) out.set(prefix, list.join('\n'));
        return;
      }
      for (i => item in list)
        flatten(item, prefix.length > 0 ? '$prefix.$i' : '$i', out);
      return;
    }
    for (field in Reflect.fields(value))
      flatten(Reflect.field(value, field), prefix.length > 0 ? '$prefix.$field' : field, out);
  }

  static function set_language(value:String):String
  {
    return language = value != null && value.length > 0 ? value : fallbackLanguage;
  }
}
#end
