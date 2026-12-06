package polymod.mods;

#if sys
import haxe.crypto.Md5;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

typedef ModFileEntry =
{
  var path:String;
  var size:Float;
  var hash:String;
}

typedef ModFingerprintData =
{
  var id:String;
  var files:Int;
  var size:Float;
  var deep:Bool;
  var entries:Array<ModFileEntry>;
}

typedef ModFingerprintDiff =
{
  var added:Array<String>;
  var removed:Array<String>;
  var changed:Array<String>;
  var same:Bool;
}

class ModFingerprint
{
  public static var ignored:Array<String> = ['_polymod_textures.json', '_polymod_originals'];

  public static var maxDeepBytes:Float = 64 * 1024 * 1024;

  public static function of(dir:String, deep:Bool = false):ModFingerprintData
  {
    final entries:Array<ModFileEntry> = [];
    var total:Float = 0;
    for (relative in files(dir))
    {
      final full:String = Path.join([dir, relative]);
      var size:Float = 0;
      try
        size = FileSystem.stat(full).size
      catch (_:Dynamic) {}
      total += size;
      entries.push({path: relative, size: size, hash: deep ? hashFile(full, size) : ''});
    }
    entries.sort((a, b) -> a.path < b.path ? -1 : (a.path > b.path ? 1 : 0));
    return {
      id: combine(entries, deep),
      files: entries.length,
      size: total,
      deep: deep,
      entries: entries
    };
  }

  public static function id(dir:String, deep:Bool = false):String
  {
    return of(dir, deep).id;
  }

  public static function combined(dirs:Array<String>, deep:Bool = false):String
  {
    return Md5.encode([for (dir in dirs) Path.withoutDirectory(Path.removeTrailingSlashes(dir)) + '=' + id(dir, deep)].join(';')).substr(0, 16);
  }

  public static function diff(a:ModFingerprintData, b:ModFingerprintData):ModFingerprintDiff
  {
    final left:Map<String, ModFileEntry> = [for (entry in a.entries) entry.path => entry];
    final right:Map<String, ModFileEntry> = [for (entry in b.entries) entry.path => entry];
    final result:ModFingerprintDiff = {
      added: [],
      removed: [],
      changed: [],
      same: false
    };
    for (path => entry in right)
    {
      final other:Null<ModFileEntry> = left.get(path);
      if (other == null) result.added.push(path);
      else if (other.size != entry.size || (other.hash != '' && entry.hash != '' && other.hash != entry.hash)) result.changed.push(path);
    }
    for (path in left.keys())
      if (!right.exists(path)) result.removed.push(path);
    result.added.sort(Reflect.compare);
    result.removed.sort(Reflect.compare);
    result.changed.sort(Reflect.compare);
    result.same = result.added.length == 0 && result.removed.length == 0 && result.changed.length == 0;
    return result;
  }

  public static function toJson(data:ModFingerprintData):String
  {
    return haxe.Json.stringify(data);
  }

  public static function fromJson(json:String):Null<ModFingerprintData>
  {
    try
    {
      final data:Dynamic = haxe.Json.parse(json);
      if (data == null || data.entries == null) return null;
      return {
        id: Std.string(data.id),
        files: Std.int(data.files),
        size: data.size,
        deep: data.deep == true,
        entries: [
          for (entry in (data.entries : Array<Dynamic>))
            {path: Std.string(entry.path), size: entry.size, hash: entry.hash == null ? '' : Std.string(entry.hash)}
        ]
      };
    }
    catch (_:Dynamic)
    {
      return null;
    }
  }

  public static function hashFile(path:String, ?size:Float):String
  {
    try
    {
      final length:Float = size != null ? size : FileSystem.stat(path).size;
      if (length > maxDeepBytes) return 'size:' + length;
      return Md5.make(File.getBytes(path)).toHex();
    }
    catch (_:Dynamic)
    {
      return '';
    }
  }

  public static function files(dir:String):Array<String>
  {
    final result:Array<String> = [];
    collect(dir, '', result, 0);
    return result;
  }

  static function collect(root:String, prefix:String, result:Array<String>, depth:Int):Void
  {
    if (depth > 32) return;
    final dir:String = prefix.length > 0 ? Path.join([root, prefix]) : root;
    if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) return;
    final entries:Array<String> = try FileSystem.readDirectory(dir) catch (_:Dynamic) [];
    for (entry in entries)
    {
      if (ModLayout.isJunk(entry) || (depth == 0 && ignored.contains(entry))) continue;
      final relative:String = prefix.length > 0 ? '$prefix/$entry' : entry;
      if (FileSystem.isDirectory(Path.join([root, relative]))) collect(root, relative, result, depth + 1);
      else
        result.push(relative);
    }
  }

  static function combine(entries:Array<ModFileEntry>, deep:Bool):String
  {
    final buffer:StringBuf = new StringBuf();
    for (entry in entries)
    {
      buffer.add(entry.path.toLowerCase());
      buffer.add(':');
      buffer.add(deep ? entry.hash : Std.string(entry.size));
      buffer.add('\n');
    }
    return Md5.encode(buffer.toString()).substr(0, 16);
  }
}
#end
