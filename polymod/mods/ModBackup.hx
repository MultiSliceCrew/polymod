package polymod.mods;

#if sys
import haxe.io.Bytes;
import haxe.io.Path;
import haxe.zip.Entry;
import haxe.zip.Reader;
import haxe.zip.Writer;
import sys.FileSystem;
import sys.io.File;

typedef ModBackupInfo =
{
  var modId:String;
  var path:String;
  var name:String;
  var created:Float;
  var size:Float;
  var label:Null<String>;
}

class ModBackup
{
  public static var root:String = 'mods/_backups';

  public static var keep:Int = 5;

  public static var skipFolders:Array<String> = ['.git', '_backups'];

  public static function backup(modId:String, dir:String, ?label:String, compress:Bool = true):Null<ModBackupInfo>
  {
    if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) return null;
    final folder:String = folderOf(modId);
    ensure(folder);
    final stamp:String = DateTools.format(Date.now(), '%Y%m%d-%H%M%S');
    final suffix:String = label != null && label.length > 0 ? '_' + sanitize(label) : '';
    var name:String = '$stamp$suffix.zip';
    var index:Int = 1;
    while (FileSystem.exists(Path.join([folder, name])))
      name = '$stamp$suffix-${index++}.zip';
    final path:String = Path.join([folder, name]);
    final tmp:String = path + '.tmp';

    final entries:haxe.ds.List<Entry> = new haxe.ds.List();
    for (relative in listFiles(dir))
    {
      final bytes:Bytes = File.getBytes(Path.join([dir, relative]));
      final entry:Entry = {
        fileName: relative,
        fileSize: bytes.length,
        fileTime: FileSystem.stat(Path.join([dir, relative])).mtime,
        compressed: false,
        dataSize: bytes.length,
        data: bytes,
        crc32: haxe.crypto.Crc32.make(bytes)
      };
      if (compress && shouldCompress(relative))
      {
        try
        {
          haxe.zip.Tools.compress(entry, 6);
        }
        catch (_:Dynamic) {}
      }
      entries.add(entry);
    }

    try
    {
      final out = File.write(tmp, true);
      new Writer(out).write(entries);
      out.close();
      if (FileSystem.exists(path)) FileSystem.deleteFile(path);
      FileSystem.rename(tmp, path);
    }
    catch (e:Dynamic)
    {
      if (FileSystem.exists(tmp)) FileSystem.deleteFile(tmp);
      return null;
    }

    prune(modId);
    return info(modId, path);
  }

  public static function list(modId:String):Array<ModBackupInfo>
  {
    final folder:String = folderOf(modId);
    if (!FileSystem.exists(folder)) return [];
    final result:Array<ModBackupInfo> = [];
    for (file in FileSystem.readDirectory(folder))
      if (Path.extension(file).toLowerCase() == 'zip') result.push(info(modId, Path.join([folder, file])));
    result.sort((a, b) -> a.created < b.created ? 1 : (a.created > b.created ? -1 : Reflect.compare(b.name, a.name)));
    return result;
  }

  public static function latest(modId:String):Null<ModBackupInfo>
  {
    return list(modId)[0];
  }

  public static function restore(backup:ModBackupInfo, targetDir:String, clean:Bool = true):Bool
  {
    if (!FileSystem.exists(backup.path)) return false;
    final entries:haxe.ds.List<Entry> = try
    {
      final input = File.read(backup.path, true);
      final list = Reader.readZip(input);
      input.close();
      list;
    }
    catch (_:Dynamic) null;
    if (entries == null) return false;

    final staging:String = Path.removeTrailingSlashes(targetDir) + '.restore-tmp';
    if (FileSystem.exists(staging)) deleteDir(staging);
    try
    {
      FileSystem.createDirectory(staging);
      for (entry in entries)
      {
        final name:String = StringTools.replace(entry.fileName, '\\', '/');
        if (!isSafe(name) || StringTools.endsWith(name, '/')) continue;
        final bytes:Bytes = Reader.unzip(entry);
        final dest:String = Path.join([staging, name]);
        ensure(Path.directory(dest));
        File.saveBytes(dest, bytes);
      }
    }
    catch (_:Dynamic)
    {
      deleteDir(staging);
      return false;
    }

    final old:String = Path.removeTrailingSlashes(targetDir) + '.restore-old';
    try
    {
      if (FileSystem.exists(old)) deleteDir(old);
      if (FileSystem.exists(targetDir))
      {
        if (clean) FileSystem.rename(targetDir, old);
        else
        {
          copyInto(staging, targetDir);
          deleteDir(staging);
          return true;
        }
      }
      FileSystem.rename(staging, targetDir);
      if (FileSystem.exists(old)) deleteDir(old);
      return true;
    }
    catch (_:Dynamic)
    {
      if (!FileSystem.exists(targetDir) && FileSystem.exists(old)) FileSystem.rename(old, targetDir);
      if (FileSystem.exists(staging)) deleteDir(staging);
      return false;
    }
  }

  public static function delete(backup:ModBackupInfo):Bool
  {
    try
    {
      if (FileSystem.exists(backup.path)) FileSystem.deleteFile(backup.path);
      return true;
    }
    catch (_:Dynamic)
    {
      return false;
    }
  }

  public static function prune(modId:String, ?count:Int):Int
  {
    final limit:Int = count ?? keep;
    if (limit <= 0) return 0;
    final all:Array<ModBackupInfo> = list(modId);
    var removed:Int = 0;
    for (i in limit...all.length)
      if (delete(all[i])) removed++;
    return removed;
  }

  public static function totalSize(?modId:String):Float
  {
    var total:Float = 0;
    final ids:Array<String> = modId != null ? [modId] : (FileSystem.exists(root) ? [
      for (f in FileSystem.readDirectory(root)) if (FileSystem.isDirectory(Path.join([root, f]))) f
    ] : []);
    for (id in ids)
      for (item in list(id))
        total += item.size;
    return total;
  }

  public static function listFiles(dir:String):Array<String>
  {
    final result:Array<String> = [];
    function walk(relative:String)
    {
      final full:String = relative.length > 0 ? Path.join([dir, relative]) : dir;
      for (name in FileSystem.readDirectory(full))
      {
        final rel:String = relative.length > 0 ? '$relative/$name' : name;
        if (FileSystem.isDirectory(Path.join([dir, rel])))
        {
          if (!skipFolders.contains(name)) walk(rel);
        }
        else
          result.push(rel);
      }
    }
    walk('');
    result.sort(Reflect.compare);
    return result;
  }

  static function info(modId:String, path:String):ModBackupInfo
  {
    final name:String = Path.withoutDirectory(path);
    final stat = FileSystem.stat(path);
    final base:String = Path.withoutExtension(name);
    final underscore:Int = base.indexOf('_');
    return {
      modId: modId,
      path: path,
      name: name,
      created: stat.mtime.getTime(),
      size: stat.size,
      label: underscore >= 0 ? base.substr(underscore + 1) : null
    };
  }

  static function isSafe(name:String):Bool
  {
    if (name.length == 0 || StringTools.startsWith(name, '/') || name.indexOf(':') >= 0) return false;
    for (part in name.split('/'))
      if (part == '..') return false;
    return true;
  }

  static function shouldCompress(path:String):Bool
  {
    return switch (Path.extension(path).toLowerCase())
    {
      case 'png' | 'jpg' | 'jpeg' | 'ogg' | 'mp3' | 'mp4' | 'webm' | 'zip' | 'astc' | 'ktx' | 'webp': false;
      default: true;
    }
  }

  static function folderOf(modId:String):String
  {
    return Path.join([root, sanitize(modId)]);
  }

  static function sanitize(value:String):String
  {
    return ~/[^A-Za-z0-9._\-]/g.replace(value, '-');
  }

  static function ensure(dir:String):Void
  {
    if (dir.length > 0 && !FileSystem.exists(dir)) FileSystem.createDirectory(dir);
  }

  static function copyInto(from:String, to:String):Void
  {
    for (relative in listFiles(from))
    {
      final dest:String = Path.join([to, relative]);
      ensure(Path.directory(dest));
      File.copy(Path.join([from, relative]), dest);
    }
  }

  static function deleteDir(dir:String):Void
  {
    if (!FileSystem.exists(dir)) return;
    for (name in FileSystem.readDirectory(dir))
    {
      final path:String = Path.join([dir, name]);
      if (FileSystem.isDirectory(path)) deleteDir(path);
      else
        FileSystem.deleteFile(path);
    }
    FileSystem.deleteDirectory(dir);
  }
}
#end
