package polymod.mods;

import haxe.Json;

typedef ModProfile =
{
  var name:String;
  var mods:Array<String>;
  @:optional var description:String;
  @:optional var created:Float;
}

typedef ModProfileCheck =
{
  var available:Array<String>;
  var missing:Array<String>;
}

class ModProfiles
{
  public static var file:String = 'mod-profiles.json';

  public static var load:Null<Void->Null<String>> = null;
  public static var save:Null<String->Void> = null;

  static var profiles:Null<Map<String, ModProfile>> = null;

  public static function list():Array<ModProfile>
  {
    final result:Array<ModProfile> = [for (profile in all()) profile];
    result.sort((a, b) -> Reflect.compare(a.name.toLowerCase(), b.name.toLowerCase()));
    return result;
  }

  public static function get(name:String):Null<ModProfile>
  {
    return all().get(key(name));
  }

  public static function exists(name:String):Bool
  {
    return all().exists(key(name));
  }

  public static function store(name:String, mods:Array<String>, ?description:String):ModProfile
  {
    final profile:ModProfile = {
      name: name,
      mods: mods.copy(),
      created: Date.now().getTime()
    };
    if (description != null) profile.description = description;
    all().set(key(name), profile);
    write();
    return profile;
  }

  public static function rename(from:String, to:String):Bool
  {
    final profile:Null<ModProfile> = get(from);
    if (profile == null || (exists(to) && key(from) != key(to))) return false;
    all().remove(key(from));
    profile.name = to;
    all().set(key(to), profile);
    write();
    return true;
  }

  public static function remove(name:String):Bool
  {
    final removed:Bool = all().remove(key(name));
    if (removed) write();
    return removed;
  }

  public static function check(profile:ModProfile, available:Array<String>):ModProfileCheck
  {
    final lower:Map<String, String> = [for (id in available) id.toLowerCase() => id];
    final result:ModProfileCheck = {available: [], missing: []};
    for (id in profile.mods)
    {
      final match:Null<String> = lower.get(id.toLowerCase());
      if (match != null) result.available.push(match);
      else
        result.missing.push(id);
    }
    return result;
  }

  public static function exportCode(profile:ModProfile):String
  {
    final data:String = Json.stringify({n: profile.name, m: profile.mods, d: profile.description});
    return 'polymod:' + haxe.crypto.Base64.urlEncode(haxe.io.Bytes.ofString(data));
  }

  public static function importCode(code:String, storeIt:Bool = true):Null<ModProfile>
  {
    if (code == null) return null;
    var text:String = StringTools.trim(code);
    if (StringTools.startsWith(text, 'polymod:')) text = text.substr(8);
    try
    {
      final data:Dynamic = Json.parse(haxe.crypto.Base64.urlDecode(text).toString());
      if (data == null || data.n == null || !Std.isOfType(data.m, Array)) return null;
      final mods:Array<String> = [for (id in (data.m : Array<Dynamic>)) Std.string(id)];
      final description:Null<String> = data.d == null ? null : Std.string(data.d);
      if (storeIt) return store(Std.string(data.n), mods, description);
      final profile:ModProfile = {name: Std.string(data.n), mods: mods};
      if (description != null) profile.description = description;
      return profile;
    }
    catch (_:Dynamic)
    {
      return null;
    }
  }

  public static function reload():Void
  {
    profiles = null;
  }

  static function key(name:String):String
  {
    return StringTools.trim(name).toLowerCase();
  }

  static function all():Map<String, ModProfile>
  {
    if (profiles != null) return profiles;
    profiles = [];
    final raw:Null<String> = read();
    if (raw == null || raw.length == 0) return profiles;
    try
    {
      final data:Dynamic = Json.parse(raw);
      final entries:Array<Dynamic> = Std.isOfType(data.profiles, Array) ? data.profiles : [];
      for (entry in entries)
      {
        if (entry == null || entry.name == null || !Std.isOfType(entry.mods, Array)) continue;
        final profile:ModProfile = {
          name: Std.string(entry.name),
          mods: [for (id in (entry.mods : Array<Dynamic>)) Std.string(id)],
          created: entry.created
        };
        if (entry.description != null) profile.description = Std.string(entry.description);
        profiles.set(key(profile.name), profile);
      }
    }
    catch (_:Dynamic) {}
    return profiles;
  }

  static function read():Null<String>
  {
    if (load != null) return load();
    #if sys
    return sys.FileSystem.exists(file) ? sys.io.File.getContent(file) : null;
    #else
    return null;
    #end
  }

  static function write():Void
  {
    final json:String = Json.stringify({version: 1, profiles: list()}, null, '  ');
    if (save != null)
    {
      save(json);
      return;
    }
    #if sys
    try
    {
      final dir:String = haxe.io.Path.directory(file);
      if (dir.length > 0 && !sys.FileSystem.exists(dir)) sys.FileSystem.createDirectory(dir);
      sys.io.File.saveContent(file, json);
    }
    catch (_:Dynamic) {}
    #end
  }
}
