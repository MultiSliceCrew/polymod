package polymod.mods;

import haxe.io.Path;
import polymod.format.JsonMerge;
import polymod.format.JsonTolerant;

using StringTools;

typedef ModRegistryOptions =
{
  var folder:String;
  var ?schema:Dynamic;
  var ?defaults:Dynamic;
  var ?owner:String;
}

typedef ModRegistryEntry =
{
  var id:String;
  var data:Dynamic;
  var path:String;
  var owner:Null<String>;
}

class ModRegistry
{
  public static var file:String = '_polymod_registries.json';

  static final types:Map<String, RegistryType> = [];

  static final listeners:Array<String->Void> = [];

  static var fromMods:Array<String> = [];

  public static function define(name:String, options:ModRegistryOptions):Void
  {
    if (options == null || options.folder == null) throw 'The registry "$name" needs a folder';
    types.set(name, new RegistryType(name, options));
  }

  public static function undefine(name:String):Bool
  {
    return types.remove(name);
  }

  public static function defined(name:String):Bool
  {
    return types.exists(name);
  }

  public static function names():Array<String>
  {
    final result:Array<String> = [for (name in types.keys()) name];
    result.sort(Reflect.compare);
    return result;
  }

  public static function get(name:String, id:String):Null<Dynamic>
  {
    return typeOf(name).entry(id)?.data;
  }

  public static function has(name:String, id:String):Bool
  {
    return typeOf(name).entry(id) != null;
  }

  public static function ids(name:String):Array<String>
  {
    return typeOf(name).order.copy();
  }

  public static function all(name:String):Array<Dynamic>
  {
    final type:RegistryType = typeOf(name);
    return [for (id in type.order) type.entry(id)?.data];
  }

  public static function find(name:String, test:(data:Dynamic) -> Bool):Array<Dynamic>
  {
    return all(name).filter(test);
  }

  public static function ownerOf(name:String, id:String):Null<String>
  {
    return typeOf(name).entry(id)?.owner;
  }

  public static function pathOf(name:String, id:String):Null<String>
  {
    return typeOf(name).entry(id)?.path;
  }

  public static function add(name:String, id:String, data:Dynamic, ?owner:String):Bool
  {
    final type:RegistryType = typeOf(name);
    final ready:Null<Dynamic> = type.prepare(id, data, []);
    if (ready == null) return false;
    type.put({id: id, data: ready, path: '', owner: owner});
    type.extra.set(id, {id: id, data: data, path: '', owner: owner});
    return true;
  }

  public static function onReload(listener:(name:String) -> Void):Void
  {
    if (!listeners.contains(listener)) listeners.push(listener);
  }

  public static function offReload(listener:(name:String) -> Void):Void
  {
    listeners.remove(listener);
  }

  public static function reload(?name:String):Void
  {
    if (name == null) loadDefinitions();
    for (key => type in types)
    {
      if (name != null && key != name) continue;
      type.loaded = false;
      for (listener in listeners)
        listener(key);
    }
  }

  static function loadDefinitions():Void
  {
    for (name in fromMods)
      types.remove(name);
    fromMods = [];

    final fileSystem = Polymod.getFileSystem();
    if (fileSystem == null) return;
    for (mod in Polymod.getLoadedMods())
    {
      if (mod.modPath == null) continue;
      final path:String = polymod.util.Util.pathJoin(mod.modPath, file);
      if (!fileSystem.exists(path)) continue;
      final data:Dynamic = JsonTolerant.tryParse(fileSystem.getFileContent(path));
      if (!JsonMerge.isObject(data))
      {
        Polymod.warning(MOD_LOAD_FAILED, 'Could not read the registries of ${mod.id}, $file is not valid JSON.');
        continue;
      }
      for (name in Reflect.fields(data))
      {
        final options:Dynamic = Reflect.field(data, name);
        if (types.exists(name))
        {
          Polymod.warning(MOD_LOAD_FAILED, '${mod.id} defines the registry "$name", which exists already.');
          continue;
        }
        if (!JsonMerge.isObject(options) || !Std.isOfType(options.folder, String))
        {
          Polymod.warning(MOD_LOAD_FAILED, 'The registry "$name" of ${mod.id} needs a "folder".');
          continue;
        }
        define(name, {
          folder: options.folder,
          schema: options.schema,
          defaults: options.defaults,
          owner: mod.id
        });
        fromMods.push(name);
      }
    }
  }

  static function typeOf(name:String):RegistryType
  {
    final type:Null<RegistryType> = types.get(name);
    if (type == null) throw 'There is no registry called "$name". The ones that exist are: ${names().join(', ')}';
    if (!type.loaded) type.load();
    return type;
  }

  public static function validate(data:Dynamic, schema:Dynamic, path:String = ''):Array<String>
  {
    final problems:Array<String> = [];
    check(data, schema, path, problems);
    return problems;
  }

  static function check(value:Dynamic, schema:Dynamic, path:String, problems:Array<String>):Void
  {
    final place:String = path.length > 0 ? '"$path"' : 'the file';
    if (Std.isOfType(schema, Array))
    {
      final options:Array<Dynamic> = schema;
      for (option in options)
        if (JsonMerge.equals(option, value)) return;
      problems.push('$place should be one of ${options.join(', ')}, but it is ${show(value)}');
      return;
    }
    if (JsonMerge.isObject(schema))
    {
      if (!JsonMerge.isObject(value))
      {
        problems.push('$place should be an object, but it is ${show(value)}');
        return;
      }
      for (key in Reflect.fields(schema))
      {
        final optional:Bool = key.endsWith('?');
        final name:String = optional ? key.substr(0, key.length - 1) : key;
        final rule:Dynamic = Reflect.field(schema, key);
        final inner:String = path.length > 0 ? '$path.$name' : name;
        if (!Reflect.hasField(value, name) || Reflect.field(value, name) == null)
        {
          if (!optional && !(Std.isOfType(rule, String) && (rule : String).endsWith('?'))) problems.push('"$inner" is missing');
          continue;
        }
        check(Reflect.field(value, name), rule, inner, problems);
      }
      return;
    }

    var type:String = Std.string(schema).trim();
    if (type.endsWith('?')) type = type.substr(0, type.length - 1);
    if (type.endsWith('[]'))
    {
      if (!Std.isOfType(value, Array))
      {
        problems.push('$place should be a list, but it is ${show(value)}');
        return;
      }
      final list:Array<Dynamic> = value;
      for (i in 0...list.length)
        check(list[i], type.substr(0, type.length - 2), '$path[$i]', problems);
      return;
    }

    final fine:Bool = switch (type.toLowerCase())
    {
      case 'string' | 'text': Std.isOfType(value, String);
      case 'number' | 'float': Std.isOfType(value, Float);
      case 'int' | 'integer': Std.isOfType(value, Float) && Math.floor(value) == (value : Float);
      case 'bool' | 'boolean': Std.isOfType(value, Bool);
      case 'object': JsonMerge.isObject(value);
      case 'list' | 'array': Std.isOfType(value, Array);
      case 'color': Std.isOfType(value, Float) || (Std.isOfType(value, String) && ~/^(#|0x)?[0-9a-f]{6}([0-9a-f]{2})?$/i.match(value));
      case 'any' | '': true;
      default:
        if (types.exists(type)) Std.isOfType(value, String) && knows(type, value);
        else
          true;
    }
    if (!fine)
    {
      if (types.exists(type)) problems.push('$place should be the ID of one of the "$type", but it is ${show(value)}');
      else
        problems.push('$place should be ${'aeiou'.indexOf(type.charAt(0)) >= 0 ? 'an' : 'a'} $type, but it is ${show(value)}');
    }
  }

  static function knows(name:String, id:String):Bool
  {
    final type:RegistryType = typeOf(name);
    return type.entry(id) != null || type.sources.exists(id);
  }

  static function show(value:Dynamic):String
  {
    if (Std.isOfType(value, String)) return '"$value"';
    if (Std.isOfType(value, Array)) return 'a list';
    if (JsonMerge.isObject(value)) return 'an object';
    return Std.string(value);
  }
}

@:allow(polymod.mods.ModRegistry)
private class RegistryType
{
  final name:String;
  final options:ModRegistryOptions;
  final folder:String;
  final extra:Map<String, ModRegistryEntry> = [];
  var entries:Map<String, ModRegistryEntry> = [];
  var order:Array<String> = [];
  var sources:Map<String, {data:Dynamic, path:String}> = [];
  var loaded:Bool = false;

  function new(name:String, options:ModRegistryOptions)
  {
    this.name = name;
    this.options = options;
    folder = Path.removeTrailingSlashes(options.folder.startsWith('assets/') ? options.folder.substr(7) : options.folder) + '/';
  }

  function entry(id:String):Null<ModRegistryEntry>
  {
    return entries.get(id);
  }

  function put(entry:ModRegistryEntry):Void
  {
    if (!entries.exists(entry.id)) order.push(entry.id);
    entries.set(entry.id, entry);
  }

  function load():Void
  {
    loaded = true;
    entries = [];
    order = [];
    sources = [];
    if (Polymod.getFileSystem() == null) return;

    for (asset in PolymodAssets.list(null))
    {
      final path:String = asset.substr(asset.indexOf(':') + 1);
      final stripped:String = path.startsWith('assets/') ? path.substr(7) : path;
      if (!stripped.startsWith(folder) || !stripped.toLowerCase().endsWith('.json')) continue;
      final id:String = Path.withoutExtension(stripped.substr(folder.length));
      if (sources.exists(id)) continue;
      final text:Null<String> = PolymodAssets.getText(asset);
      if (text == null) continue;
      final data:Dynamic = JsonTolerant.tryParse(text);
      if (data == null)
      {
        Polymod.warning(MOD_LOAD_FAILED, '$stripped is not valid JSON.');
        continue;
      }
      sources.set(id, {data: data, path: asset});
    }
    for (id => entry in extra)
      sources.set(id, {data: entry.data, path: ''});

    final found:Array<String> = [for (id in sources.keys()) id];
    found.sort(Reflect.compare);
    for (id in found)
    {
      final source = sources.get(id);
      final ready:Null<Dynamic> = prepare(id, source.data, []);
      if (ready == null) continue;
      final owner:Null<String> = extra.exists(id) ? extra.get(id).owner : Polymod.getModIdOf(source.path);
      put({id: id, data: ready, path: source.path, owner: owner});
    }
  }

  function prepare(id:String, source:Dynamic, chain:Array<String>):Null<Dynamic>
  {
    final data:Null<Dynamic> = inherit(id, source, chain);
    if (data == null) return null;
    final whole:Dynamic = options.defaults == null ? data : JsonMerge.merge(options.defaults, data);
    if (JsonMerge.isObject(whole) && !Reflect.hasField(whole, 'id')) Reflect.setField(whole, 'id', id);
    if (options.schema != null)
    {
      final problems:Array<String> = ModRegistry.validate(whole, options.schema);
      if (problems.length > 0)
      {
        Polymod.warning(MOD_LOAD_FAILED, '$folder$id.json was left out of "$name":\n- ${problems.join('\n- ')}');
        return null;
      }
    }
    return whole;
  }

  function inherit(id:String, source:Dynamic, chain:Array<String>):Null<Dynamic>
  {
    if (!JsonMerge.isObject(source)) return JsonMerge.copy(source);
    final parent:Dynamic = Reflect.field(source, 'extends');
    if (!Std.isOfType(parent, String)) return JsonMerge.copy(source);
    if (chain.contains(id))
    {
      Polymod.warning(MOD_LOAD_FAILED, 'These entries of "$name" extend each other in a circle: ${chain.concat([id]).join(' -> ')}');
      return null;
    }
    final base = sources.get(parent);
    if (base == null)
    {
      Polymod.warning(MOD_LOAD_FAILED, '$folder$id.json extends "$parent", which is not in "$name".');
      return null;
    }
    final parentData:Null<Dynamic> = inherit(parent, base.data, chain.concat([id]));
    if (parentData == null) return null;
    final own:Dynamic = JsonMerge.copy(source);
    Reflect.deleteField(own, 'extends');
    Reflect.deleteField(parentData, 'id');
    return JsonMerge.merge(parentData, own);
  }
}
