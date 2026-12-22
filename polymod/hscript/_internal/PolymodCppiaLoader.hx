package polymod.hscript._internal;

import polymod.hscript._internal.PolymodCppiaScanner.CppiaScan;

typedef CppiaFile =
{
  var path:String;
  var data:haxe.io.Bytes;
}

typedef CppiaOutline =
{
  var signature:String;

  var provides:Array<String>;

  var uses:Array<String>;

  var parents:Map<String, Array<String>>;
}

class PolymodCppiaLoader
{
  static final BASIC_TYPES:Array<String> = ['', 'Int', 'Float', 'Bool', 'String', 'Dynamic', 'Void', 'Array', 'Class', 'Enum', 'Null', 'Any'];

  static final outlines:Map<String, CppiaOutline> = new Map<String, CppiaOutline>();

  public static function outline(data:haxe.io.Bytes, path:String):Null<CppiaOutline>
  {
    if (data == null || data.length == 0) return null;

    var signature:String = '${data.length}:${haxe.crypto.Crc32.make(data)}';
    var known:Null<CppiaOutline> = outlines.get(path);
    if (known != null && known.signature == signature) return known;

    var scan:CppiaScan = null;
    try
    {
      scan = PolymodCppiaScanner.scanDeclarations(data);
    }
    catch (_:Dynamic)
    {
      return null;
    }
    if (scan.binary || scan.suspect) return null;

    var names:Array<String> = [for (raw in scan.types) PolymodCppiaClassReference.normalizeTypeName(raw)];
    var nameAt = (id:Int) -> id > 0 && id < names.length ? names[id] : '';

    var result:CppiaOutline =
      {
        signature: signature,
        provides: [],
        uses: [],
        parents: new Map<String, Array<String>>()
      };

    for (id => related in scan.ancestry)
    {
      var name:String = nameAt(id);
      if (name.length == 0 || name == PolymodCppiaClassReference.MANIFEST_CLASS) continue;
      result.provides.push(name);
      result.parents.set(name, [for (parent in related) if (nameAt(parent).length > 0) nameAt(parent)]);
    }

    for (name in names)
    {
      if (BASIC_TYPES.contains(name) || name == PolymodCppiaClassReference.MANIFEST_CLASS) continue;
      if (!result.provides.contains(name) && !result.uses.contains(name)) result.uses.push(name);
    }

    result.provides.sort(Reflect.compare);
    outlines.set(path, result);
    return result;
  }

  public static function sort(files:Array<CppiaFile>):Array<CppiaFile>
  {
    if (files.length < 2) return files.copy();

    var providers:Map<String, Int> = new Map<String, Int>();
    var found:Array<Null<CppiaOutline>> = [for (file in files) outline(file.data, file.path)];

    for (i in 0...files.length)
    {
      var entry:Null<CppiaOutline> = found[i];
      if (entry == null) continue;
      for (name in entry.provides)
        providers.set(name, i);
    }

    var result:Array<CppiaFile> = [];
    var state:Array<Int> = [for (_ in files) 0];

    function visit(index:Int):Void
    {
      if (state[index] != 0) return;
      state[index] = 1;

      var entry:Null<CppiaOutline> = found[index];
      if (entry != null)
      {
        for (name in entry.uses)
        {
          var from:Null<Int> = providers.get(name);
          if (from != null && from != index) visit(from);
        }
      }

      state[index] = 2;
      result.push(files[index]);
    }

    for (i in 0...files.length)
      visit(i);

    return result;
  }

  public static function loadAll(files:Array<CppiaFile>):Map<String, Bool>
  {
    var results:Map<String, Bool> = new Map<String, Bool>();

    PolymodCppiaClassReference.holdLoadHooks();

    for (file in sort(files))
    {
      var registered:Array<String> = [];
      try
      {
        registered = PolymodCppiaClassReference.registerModule(file.data, file.path);
      }
      catch (e:Dynamic)
      {
        Polymod.error(SCRIPT_PARSE_FAILED, 'Could not load compiled script "${file.path}": $e', SCRIPT_RUNTIME);
      }

      results.set(file.path, registered.length > 0);

      if (registered.length == 0)
      {
        Polymod.warning(SCRIPT_PARSE_FAILED, 'Compiled script "${file.path}" registered no classes, so nothing in it can be used.', SCRIPT_RUNTIME);
      }
    }

    PolymodCppiaClassReference.runLoadHooks();

    return results;
  }

  public static function missingTypes(data:haxe.io.Bytes, path:String):Array<String>
  {
    var entry:Null<CppiaOutline> = outline(data, path);
    if (entry == null) return [];

    var result:Array<String> = [];
    for (name in entry.uses)
    {
      if (name.indexOf('.') < 0 && name.toUpperCase() == name) continue;
      if (PolymodCppiaClassReference.isScriptClass(name)) continue;

      var known:Bool = false;
      try
      {
        known = Type.resolveClass(name) != null || Type.resolveEnum(name) != null;
      }
      catch (_:Dynamic) {}

      if (!known) result.push(name);
    }
    return result;
  }
}
