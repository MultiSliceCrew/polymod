package polymod.fs;

using StringTools;

@:nullSafety
class ModFileIndex
{
  public final root:String;

  public final ignoreCase:Bool;

  public var count(default, null):Int = 0;

  var top:Map<String, Bool> = [];

  var files:Map<String, String> = [];

  var folders:Map<String, String> = [];

  var lowerFiles:Map<String, String> = [];

  var lowerFolders:Map<String, String> = [];

  public function new(root:String, list:Array<String>, ignoreCase:Bool = true)
  {
    this.root = root;
    this.ignoreCase = ignoreCase;
    build(list);
  }

  public function exists(path:String):Bool
  {
    if (files.exists(path) || folders.exists(path)) return true;
    if (!ignoreCase || !mayHave(path)) return false;
    final lower:String = path.toLowerCase();
    return lowerFiles.exists(lower) || lowerFolders.exists(lower);
  }

  public function isFile(path:String):Bool
  {
    return files.exists(path) || (ignoreCase && mayHave(path) && lowerFiles.exists(path.toLowerCase()));
  }

  public function isFolder(path:String):Bool
  {
    return folders.exists(path) || (ignoreCase && mayHave(path) && lowerFolders.exists(path.toLowerCase()));
  }

  public function resolve(path:String):Null<String>
  {
    final exact:Null<String> = files.get(path) ?? folders.get(path);
    if (exact != null) return exact;
    if (!ignoreCase) return null;
    final lower:String = path.toLowerCase();
    return lowerFiles.get(lower) ?? lowerFolders.get(lower);
  }

  public function list(folder:String = '', ?extension:String):Array<String>
  {
    final prefix:String = folder.length == 0 || folder.endsWith('/') ? folder : folder + '/';
    final start:String = ignoreCase ? prefix.toLowerCase() : prefix;
    final end:Null<String> = extension == null ? null : '.' + extension.toLowerCase();
    final result:Array<String> = [];
    for (path in files)
    {
      if (start.length > 0 && !(ignoreCase ? path.toLowerCase() : path).startsWith(start)) continue;
      if (end != null && !path.toLowerCase().endsWith(end)) continue;
      result.push(path);
    }
    result.sort(Reflect.compare);
    return result;
  }

  public function add(path:String):Void
  {
    update([path], []);
  }

  public function remove(path:String):Void
  {
    update([], [path]);
  }

  public function update(added:Array<String>, removed:Array<String>):Void
  {
    final gone:Map<String, Bool> = [];
    var changed:Bool = false;
    for (path in removed)
    {
      final known:Null<String> = resolve(path);
      if (known == null) continue;
      gone.set(known, true);
      changed = true;
    }
    for (path in added)
      if (path.length > 0 && !files.exists(path)) changed = true;
    if (!changed) return;

    final next:Array<String> = [for (file in files) if (!isInside(file, gone)) file];
    build(next.concat(added));
  }

  static function isInside(file:String, gone:Map<String, Bool>):Bool
  {
    if (gone.exists(file)) return true;
    var slash:Int = file.lastIndexOf('/');
    while (slash > 0)
    {
      if (gone.exists(file.substr(0, slash))) return true;
      slash = file.lastIndexOf('/', slash - 1);
    }
    return false;
  }

  public function toString():String
  {
    return 'ModFileIndex($root, $count files)';
  }

  inline function mayHave(path:String):Bool
  {
    final slash:Int = path.indexOf('/');
    return top.exists((slash < 0 ? path : path.substr(0, slash)).toLowerCase());
  }

  function build(list:Array<String>):Void
  {
    final nextTop:Map<String, Bool> = [];
    final nextFiles:Map<String, String> = [];
    final nextFolders:Map<String, String> = [];
    final nextLowerFiles:Map<String, String> = [];
    final nextLowerFolders:Map<String, String> = [];
    var total:Int = 0;
    for (path in list)
    {
      if (path == null || path.length == 0 || nextFiles.exists(path)) continue;
      nextFiles.set(path, path);
      if (ignoreCase) nextLowerFiles.set(path.toLowerCase(), path);
      total++;
      var slash:Int = path.lastIndexOf('/');
      while (slash > 0)
      {
        final folder:String = path.substr(0, slash);
        if (nextFolders.exists(folder)) break;
        nextFolders.set(folder, folder);
        if (ignoreCase) nextLowerFolders.set(folder.toLowerCase(), folder);
        slash = folder.lastIndexOf('/');
      }
      final first:Int = path.indexOf('/');
      nextTop.set((first < 0 ? path : path.substr(0, first)).toLowerCase(), true);
    }
    top = nextTop;
    files = nextFiles;
    folders = nextFolders;
    lowerFiles = nextLowerFiles;
    lowerFolders = nextLowerFolders;
    count = total;
  }
}
