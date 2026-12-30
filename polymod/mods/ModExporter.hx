package polymod.mods;

#if sys
import haxe.io.Bytes;
import haxe.io.Path;
import haxe.zip.Entry;
import haxe.zip.Writer;
import sys.FileSystem;
import sys.io.File;

using StringTools;

typedef ModExportResult =
{
  path:String,
  files:Int,
  bytes:Int,
  skipped:Array<String>
}

class ModExporter
{
  public static final DEFAULT_EXCLUDE:Array<String> = [
    '_polymod_originals',
    '_polymod_textures.json',
    '_multislice_psych.json',
    '.git',
    '.DS_Store',
    'Thumbs.db'
  ];

  /**
   * Polymod files that belong to the mod itself and are always exported.
   */
  public static final KEEP:Array<String> = ['_polymod_meta.json', '_polymod_icon.png', '_polymod_settings.json', '_polymod_redirects.json', '_polymod_conditions.json',
    '_polymod_registries.json', '_polymod_pack.txt'];

  static final STORED_EXTENSIONS:Array<String> = ['png', 'jpg', 'jpeg', 'ogg', 'mp3', 'mp4', 'webm', 'zip', 'astc', 'ktx', 'ktx2', 'webp', 'gif'];

  public static function excluded(relative:String, exclude:Array<String>):Bool
  {
    for (part in relative.split('/'))
    {
      if (exclude.contains(part)) return true;
      if (part.startsWith('_polymod_') && !KEEP.contains(part)) return true;
    }
    return exclude.contains(relative);
  }

  public static function collect(dir:String, ?exclude:Array<String>):Array<String>
  {
    final rules:Array<String> = exclude ?? DEFAULT_EXCLUDE;
    final result:Array<String> = [];
    final root:String = Path.removeTrailingSlashes(Path.normalize(dir));
    final skipped:Array<String> = exclude == null && FileSystem.exists('$root/${ModManifest.file}') ? ModProject.workFolders : [];
    final stack:Array<String> = [''];
    while (stack.length > 0)
    {
      final relative:String = stack.pop();
      final full:String = relative.length == 0 ? root : '$root/$relative';
      for (name in FileSystem.readDirectory(full))
      {
        if (relative.length == 0 && skipped.contains(name.toLowerCase())) continue;
        final child:String = relative.length == 0 ? name : '$relative/$name';
        if (excluded(child, rules)) continue;
        if (FileSystem.isDirectory('$root/$child')) stack.push(child);
        else
          result.push(child);
      }
    }
    result.sort((a, b) -> a < b ? -1 : (a > b ? 1 : 0));
    return result;
  }

  public static function zip(dir:String, outPath:String, ?exclude:Array<String>, ?prefix:String, compressLevel:Int = 6):ModExportResult
  {
    final root:String = Path.removeTrailingSlashes(Path.normalize(dir));
    if (!FileSystem.exists(root) || !FileSystem.isDirectory(root)) throw 'Not a folder: $dir';
    final files:Array<String> = collect(root, exclude);
    final entries:List<Entry> = new List();
    final skipped:Array<String> = [];
    var total:Int = 0;
    final base:String = prefix == null || prefix.length == 0 ? '' : Path.addTrailingSlash(prefix);
    final outFull:String = Path.normalize(FileSystem.absolutePath(outPath));
    for (relative in files)
    {
      final full:String = '$root/$relative';
      if (Path.normalize(FileSystem.absolutePath(full)) == outFull) continue;
      var data:Bytes;
      try
      {
        data = File.getBytes(full);
      }
      catch (e:Dynamic)
      {
        skipped.push(relative);
        continue;
      }
      final stat = FileSystem.stat(full);
      final entry:Entry = {
        fileName: base + relative,
        fileSize: data.length,
        fileTime: stat.mtime,
        compressed: false,
        dataSize: data.length,
        data: data,
        crc32: haxe.crypto.Crc32.make(data)
      };
      final extension:String = Path.extension(relative).toLowerCase();
      if (compressLevel > 0 && data.length > 64 && !STORED_EXTENSIONS.contains(extension))
      {
        try
        {
          haxe.zip.Tools.compress(entry, compressLevel);
          if (entry.dataSize >= data.length)
          {
            entry.compressed = false;
            entry.data = data;
            entry.dataSize = data.length;
          }
        }
        catch (e:Dynamic)
        {
          entry.compressed = false;
          entry.data = data;
          entry.dataSize = data.length;
        }
      }
      total += data.length;
      entries.add(entry);
    }
    final folder:String = Path.directory(outFull);
    if (folder.length > 0 && !FileSystem.exists(folder)) FileSystem.createDirectory(folder);
    final output = File.write(outFull, true);
    try
    {
      new Writer(output).write(entries);
    }
    catch (e:Dynamic)
    {
      output.close();
      throw e;
    }
    output.close();
    return {
      path: outFull,
      files: entries.length,
      bytes: total,
      skipped: skipped
    };
  }

  public static function exportMod(modDir:String, outFolder:String, ?version:String, ?exclude:Array<String>):ModExportResult
  {
    final name:String = Path.withoutDirectory(Path.removeTrailingSlashes(Path.normalize(modDir)));
    final safe:String = ~/[^A-Za-z0-9._-]+/g.replace(name, '_');
    final suffix:String = version == null || version.length == 0 ? '' : '-' + ~/[^A-Za-z0-9._-]+/g.replace(version, '_');
    return zip(modDir, Path.join([outFolder, '$safe$suffix.zip']), exclude, name);
  }
}
#end
