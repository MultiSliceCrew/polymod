package polymod.mods;

import haxe.io.Bytes;
import haxe.io.Path;

using StringTools;

typedef ModLayerEntry =
{
  var path:String;
  @:optional var source:String;
  @:optional var make:Void->Null<Bytes>;
}

@:nullSafety
class ModLayer
{
  static inline final KEEP_BYTES:Int = 1024 * 1024;

  public final name:String;

  public final replaces:Bool;

  public var count(default, null):Int = 0;

  final entries:Map<String, ModLayerEntry> = [];

  final folders:Map<String, Array<String>> = [];

  final paths:Map<String, String> = [];

  final hidden:Array<String> = [];

  final made:Map<String, Null<Bytes>> = [];

  public function new(name:String, replaces:Bool = false)
  {
    this.name = name;
    this.replaces = replaces;
  }

  public function link(path:String, source:String):Bool
  {
    final added:Bool = add({path: path, source: source});
    if (added) paths.set(source.toLowerCase(), path);
    return added;
  }

  public function make(path:String, maker:Void->Null<Bytes>):Bool
  {
    return add({path: path, make: maker});
  }

  public function makeText(path:String, maker:Void->Null<String>):Bool
  {
    return make(path, () ->
    {
      final text:Null<String> = maker();
      return text == null ? null : Bytes.ofString(text);
    });
  }

  public function add(entry:ModLayerEntry):Bool
  {
    final key:String = entry.path.toLowerCase();
    if (key.length == 0 || entries.exists(key)) return false;
    entries.set(key, entry);
    count++;

    var child:String = entry.path;
    while (child.length > 0)
    {
      final folder:String = Path.directory(child);
      final folderKey:String = folder.toLowerCase();
      final childName:String = Path.withoutDirectory(child);
      var list:Null<Array<String>> = folders.get(folderKey);
      if (list == null)
      {
        list = [];
        folders.set(folderKey, list);
      }
      if (!list.contains(childName)) list.push(childName);
      child = folder;
    }
    return true;
  }

  public function hide(path:String):Void
  {
    final key:String = path.toLowerCase();
    if (!hidden.contains(key)) hidden.push(key);
  }

  public function isHidden(path:String):Bool
  {
    if (hidden.length == 0) return false;
    final key:String = path.toLowerCase();
    for (item in hidden)
      if (key == item || (key.startsWith(item) && key.fastCodeAt(item.length) == '/'.code)) return true;
    return false;
  }

  public function isEmpty():Bool
  {
    return count == 0 && hidden.length == 0;
  }

  public function has(path:String):Bool
  {
    return entries.exists(path.toLowerCase());
  }

  public function resolve(path:String):Null<ModLayerEntry>
  {
    return entries.get(path.toLowerCase());
  }

  public function pathOf(source:String):Null<String>
  {
    return paths.get(source.toLowerCase());
  }

  public function isFolder(path:String):Bool
  {
    return folders.exists(path.toLowerCase());
  }

  public function children(folder:String):Array<String>
  {
    return folders.get(folder.toLowerCase()) ?? [];
  }

  public function files():Array<String>
  {
    final result:Array<String> = [for (entry in entries) entry.path];
    result.sort(Reflect.compare);
    return result;
  }

  public function bytes(entry:ModLayerEntry, read:String->Null<Bytes>):Null<Bytes>
  {
    final source:Null<String> = entry.source;
    if (source != null) return read(source);
    final key:String = entry.path.toLowerCase();
    if (made.exists(key)) return made.get(key);
    final maker:Null<Void->Null<Bytes>> = entry.make;
    if (maker == null) return null;
    var result:Null<Bytes> = null;
    try
    {
      result = maker();
    }
    catch (e:Dynamic)
    {
      Polymod.warning(MOD_LOAD_FAILED, 'Could not make ${entry.path}: $e');
    }
    if (result == null || result.length < KEEP_BYTES) made.set(key, result);
    return result;
  }
}
