package polymod.mods;

#if sys
import sys.FileSystem;

typedef ModFolderChanges =
{
  var added:Array<String>;

  var removed:Array<String>;

  var updated:Array<String>;
}

class ModFolderState
{
  public final root:String;

  var entries:Map<String, String> = [];

  var cursor:Int = 0;

  public function new(root:String)
  {
    this.root = root;
    capture();
  }

  public function capture():Void
  {
    entries = read();
  }

  public function changes(remember:Bool = true):Null<ModFolderChanges>
  {
    final now:Map<String, String> = read();
    final result:ModFolderChanges = {added: [], removed: [], updated: []};
    for (name => stamp in now)
    {
      if (!entries.exists(name)) result.added.push(name);
      else if (entries.get(name) != stamp) result.updated.push(name);
    }
    for (name in entries.keys())
      if (!now.exists(name)) result.removed.push(name);
    if (remember) entries = now;
    if (result.added.length + result.removed.length + result.updated.length == 0) return null;
    for (list in [result.added, result.removed, result.updated]) list.sort(Reflect.compare);
    return result;
  }

  public function changed():Bool
  {
    return changes(false) != null;
  }

  public function poll(amount:Int = 4):Bool
  {
    final names:Array<String> = list();
    var known:Int = 0;
    for (_ in entries) known++;
    if (names.length != known) return true;
    for (name in names)
      if (!entries.exists(name)) return true;

    for (_ in 0...(amount < names.length ? amount : names.length))
    {
      final name:String = names[cursor++ % names.length];
      if ((stampOf(root + '/' + name) ?? '') != entries.get(name)) return true;
    }
    return false;
  }

  function list():Array<String>
  {
    try
    {
      if (!FileSystem.exists(root) || !FileSystem.isDirectory(root)) return [];
      final names:Array<String> = FileSystem.readDirectory(root).filter(name -> !ignored(name));
      names.sort(Reflect.compare);
      return names;
    }
    catch (_:Dynamic)
    {
      return [];
    }
  }

  function read():Map<String, String>
  {
    return [for (name in list()) name => stampOf(root + '/' + name) ?? ''];
  }

  static function ignored(name:String):Bool
  {
    if (name.length == 0 || ModWatcher.ignored(name)) return true;
    final first:String = name.charAt(0);
    if (first == '.' || first == '_') return true;
    return StringTools.endsWith(name.toLowerCase(), '.txt');
  }

  static function stampOf(path:String):Null<String>
  {
    try
    {
      final stat = FileSystem.stat(path);
      if (!FileSystem.isDirectory(path)) return '${stat.size}:${stat.mtime.getTime()}';
      var result:String = 'd';
      for (file in [PolymodConfig.modMetadataFile, ModManifest.file].concat(PolymodConfig.modIconFile).concat(ModProject.icons))
      {
        if (!FileSystem.exists(path + '/' + file)) continue;
        final inner = FileSystem.stat(path + '/' + file);
        result += '|$file:${inner.size}:${inner.mtime.getTime()}';
      }
      return result;
    }
    catch (_:Dynamic)
    {
      return null;
    }
  }
}
#end
