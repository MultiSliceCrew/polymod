package polymod.mods;

#if sys
import haxe.Json;
import haxe.io.Bytes;
import haxe.io.Path;
import haxe.zip.Entry;
import haxe.zip.Writer;
import polymod.util.zip.ZipParser;
import sys.FileSystem;
import sys.io.File;

using StringTools;

typedef ModPackMod =
{
  id:String,
  folder:String,
  ?title:String,
  ?version:String,
  files:Int,
  bytes:Float,
  /**
   * SHA-256 of every file, by its path inside the mod folder.
   */
  ?hashes:haxe.DynamicAccess<String>
}

typedef ModPackManifest =
{
  format:Int,
  name:String,
  ?description:String,
  ?author:String,
  created:Float,
  mods:Array<ModPackMod>,
  order:Array<String>,
  ?enabled:Array<String>,
  /**
   * SHA-256 over every file path and hash of the pack. Publish it next to the download so players can compare.
   */
  ?digest:String
}

typedef ModPackVerifyResult =
{
  /**
   * Every file is present and matches its hash, and nothing was added.
   */
  ok:Bool,
  /**
   * Whether the pack has hashes to check. Packs made before hashes were added can't be verified.
   */
  verified:Bool,
  ?digest:String,
  digestMatches:Bool,
  missing:Array<String>,
  corrupted:Array<String>,
  unexpected:Array<String>
}

typedef ModPackInstallResult =
{
  manifest:ModPackManifest,
  installed:Array<String>,
  replaced:Array<String>,
  skipped:Array<String>,
  files:Int,
  errors:Array<String>,
  /**
   * Mods that were not installed because a file was missing, changed or added after the pack was made.
   */
  ?rejected:Array<String>
}

/**
 * Bundles several mods and their load order into one zip, to share a whole setup at once.
 * Each mod sits in its own folder inside the zip, next to `_polymod_pack.json`.
 */
class ModPack
{
  public static final MANIFEST:String = '_polymod_pack.json';

  public static final FORMAT:Int = 2;

  /**
   * Refuse to install a mod whose files don't match the hashes in the pack.
   */
  public static var verifyOnInstall:Bool = true;

  /**
   * Writes the mods in `ids` (folder names inside `modRoot`) to a modpack zip, keeping their order.
   */
  public static function export(modRoot:String, ids:Array<String>, outPath:String, name:String, ?description:String, ?author:String,
      ?enabled:Array<String>, ?exclude:Array<String>, compressLevel:Int = 6):ModExporter.ModExportResult
  {
    final root:String = Path.removeTrailingSlashes(Path.normalize(modRoot));
    final entries:List<Entry> = new List();
    final skipped:Array<String> = [];
    final mods:Array<ModPackMod> = [];
    var total:Float = 0;
    for (id in ids)
    {
      final dir:String = '$root/$id';
      if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir))
      {
        skipped.push(id);
        continue;
      }
      final meta:Dynamic = readMeta(dir);
      var files:Int = 0;
      var bytes:Float = 0;
      final hashes:haxe.DynamicAccess<String> = {};
      for (relative in ModExporter.collect(dir, exclude))
      {
        final data:Null<Bytes> = try File.getBytes('$dir/$relative') catch (e:Dynamic) null;
        if (data == null)
        {
          skipped.push('$id/$relative');
          continue;
        }
        entries.add(makeEntry('$id/$relative', data, FileSystem.stat('$dir/$relative').mtime, compressLevel));
        hashes.set(relative, hash(data));
        files++;
        bytes += data.length;
      }
      total += bytes;
      mods.push({
        id: id,
        folder: id,
        title: meta != null && meta.title != null ? Std.string(meta.title) : null,
        version: meta != null && meta.mod_version != null ? Std.string(meta.mod_version) : null,
        files: files,
        bytes: bytes,
        hashes: hashes
      });
    }
    final manifest:ModPackManifest = {
      format: FORMAT,
      name: name,
      description: description,
      author: author,
      created: Date.now().getTime(),
      mods: mods,
      order: [for (mod in mods) mod.id],
      enabled: enabled != null ? [for (id in enabled) if (ids.contains(id)) id] : null
    };
    manifest.digest = digest(manifest);
    entries.push(makeEntry(MANIFEST, Bytes.ofString(Json.stringify(manifest, null, '  ')), Date.now(), compressLevel));

    final outFull:String = Path.normalize(FileSystem.absolutePath(outPath));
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
      bytes: Std.int(total),
      skipped: skipped
    };
  }

  /**
   * Reads the manifest of a modpack zip, or null when the zip is not a modpack.
   */
  public static function inspect(zipPath:String):Null<ModPackManifest>
  {
    final parser:Null<ZipParser> = open(zipPath);
    return parser == null ? null : readManifest(parser);
  }

  public static function isModPack(zipPath:String):Bool
  {
    return inspect(zipPath) != null;
  }

  /**
   * Extracts the mods of a modpack into `modRoot`. Mods already installed are skipped unless `overwrite` is set,
   * in which case their old folder is replaced. Returns what happened to each mod.
   */
  public static function install(zipPath:String, modRoot:String, overwrite:Bool = false, ?onProgress:(done:Int, total:Int) -> Void):Null<ModPackInstallResult>
  {
    final parser:Null<ZipParser> = open(zipPath);
    if (parser == null) return null;
    final manifest:Null<ModPackManifest> = readManifest(parser);
    if (manifest == null) return null;

    final root:String = Path.removeTrailingSlashes(Path.normalize(modRoot));
    if (!FileSystem.exists(root)) FileSystem.createDirectory(root);
    final result:ModPackInstallResult = {
      manifest: manifest,
      installed: [],
      replaced: [],
      skipped: [],
      files: 0,
      errors: []
    };

    final wanted:Map<String, String> = [];
    for (mod in manifest.mods)
    {
      final folder:String = safeName(mod.folder);
      if (folder == null)
      {
        result.errors.push('Bad folder name: ${mod.folder}');
        continue;
      }
      final target:String = '$root/$folder';
      if (FileSystem.exists(target))
      {
        if (!overwrite)
        {
          result.skipped.push(folder);
          continue;
        }
        result.replaced.push(folder);
      }
      wanted.set(folder, '$root/.${folder}.packing');
    }

    final hashesByFolder:Map<String, haxe.DynamicAccess<String>> = [];
    if (verifyOnInstall)
      for (mod in manifest.mods)
        if (mod.hashes != null && safeName(mod.folder) != null) hashesByFolder.set(safeName(mod.folder), mod.hashes);
    final bad:Map<String, Bool> = [];
    result.rejected = [];
    final names:Array<String> = [for (name in parser.centralDirectoryRecords.keys()) name];
    final work:Array<String> = [
      for (name in names)
        if (!name.endsWith('/') && wanted.exists(name.split('/')[0]) && safeRelative(name) != null) name
    ];
    var done:Int = 0;
    for (folder => staging in wanted)
      if (FileSystem.exists(staging)) removeTree(staging);

    for (name in work)
    {
      final relative:String = safeRelative(name);
      final folder:String = relative.split('/')[0];
      final inside:String = relative.substr(folder.length + 1);
      final target:String = '${wanted.get(folder)}/$inside';
      try
      {
        final data:Bytes = readEntry(parser, name);
        final expected:Null<haxe.DynamicAccess<String>> = hashesByFolder.get(folder);
        if (expected != null)
        {
          final want:Null<String> = expected.get(inside);
          if (want == null || hash(data) != want)
          {
            result.errors.push(want == null ? '$name was added to the pack after it was made' : '$name does not match its hash');
            bad.set(folder, true);
            done++;
            if (onProgress != null) onProgress(done, work.length);
            continue;
          }
        }
        makeFolder(Path.directory(target));
        File.saveBytes(target, data);
        result.files++;
      }
      catch (e:Dynamic)
      {
        result.errors.push('$name: $e');
      }
      done++;
      if (onProgress != null) onProgress(done, work.length);
    }

    for (folder => expected in hashesByFolder)
    {
      if (!wanted.exists(folder)) continue;
      for (relative in expected.keys())
      {
        if (!work.contains('$folder/$relative'))
        {
          result.errors.push('$folder/$relative is missing from the pack');
          bad.set(folder, true);
        }
      }
    }
    for (folder => staging in wanted)
    {
      final target:String = '$root/$folder';
      if (bad.exists(folder))
      {
        if (FileSystem.exists(staging)) removeTree(staging);
        result.rejected.push(folder);
        result.replaced.remove(folder);
        continue;
      }
      if (!FileSystem.exists(staging))
      {
        result.errors.push('No files for $folder');
        continue;
      }
      if (FileSystem.exists(target)) removeTree(target);
      FileSystem.rename(staging, target);
      if (!result.replaced.contains(folder)) result.installed.push(folder);
    }
    return result;
  }

  /**
   * The load order of the modpack limited to the mods found in `available`.
   */
  public static function orderFor(manifest:ModPackManifest, available:Array<String>):Array<String>
  {
    final source:Array<String> = manifest.enabled != null ? [for (id in manifest.order) if (manifest.enabled.contains(id)) id] : manifest.order;
    return [for (id in source) if (available.contains(id)) id];
  }

  static function open(zipPath:String):Null<ZipParser>
  {
    if (!FileSystem.exists(zipPath)) return null;
    return try new ZipParser(zipPath) catch (e:Dynamic) null;
  }

  static function readManifest(parser:ZipParser):Null<ModPackManifest>
  {
    if (!parser.centralDirectoryRecords.exists(MANIFEST)) return null;
    final data:Dynamic = try Json.parse(readEntry(parser, MANIFEST).toString()) catch (e:Dynamic) null;
    if (data == null || data.mods == null || !Std.isOfType(data.mods, Array)) return null;
    final mods:Array<ModPackMod> = [];
    for (item in (data.mods : Array<Dynamic>))
    {
      if (item == null || item.id == null) continue;
      mods.push({
        id: Std.string(item.id),
        folder: item.folder != null ? Std.string(item.folder) : Std.string(item.id),
        title: item.title,
        version: item.version,
        files: item.files != null ? Std.int(item.files) : 0,
        bytes: item.bytes != null ? item.bytes : 0,
        hashes: item.hashes
      });
    }
    return {
      format: data.format != null ? Std.int(data.format) : FORMAT,
      name: data.name != null ? Std.string(data.name) : 'Modpack',
      description: data.description,
      author: data.author,
      created: data.created != null ? data.created : 0,
      mods: mods,
      order: data.order != null ? [for (id in (data.order : Array<Dynamic>)) Std.string(id)] : [for (mod in mods) mod.id],
      enabled: data.enabled != null ? [for (id in (data.enabled : Array<Dynamic>)) Std.string(id)] : null,
      digest: data.digest != null ? Std.string(data.digest) : null
    };
  }

  /**
   * SHA-256 of a file's bytes as hex.
   */
  public static function hash(data:Bytes):String
  {
    return haxe.crypto.Sha256.make(data).toHex();
  }

  /**
   * The digest of a manifest: SHA-256 over the sorted `folder/path:hash` lines of every mod. Null when it has no hashes.
   */
  public static function digest(manifest:ModPackManifest):Null<String>
  {
    final lines:Array<String> = [];
    for (mod in manifest.mods)
    {
      if (mod.hashes == null) return null;
      for (relative => value in mod.hashes)
        lines.push('${mod.folder}/$relative:$value');
    }
    lines.sort((a, b) -> a < b ? -1 : (a > b ? 1 : 0));
    return haxe.crypto.Sha256.encode(lines.join('\n'));
  }

  /**
   * Checks every file of a modpack against the hashes in its manifest without installing it.
   * `expectedDigest`, when given, is compared with the pack's digest, so a pack can be checked against the one its author published.
   */
  public static function verify(zipPath:String, ?expectedDigest:String):Null<ModPackVerifyResult>
  {
    final parser:Null<ZipParser> = open(zipPath);
    if (parser == null) return null;
    final manifest:Null<ModPackManifest> = readManifest(parser);
    if (manifest == null) return null;
    final result:ModPackVerifyResult = {
      ok: true,
      verified: true,
      digest: digest(manifest),
      digestMatches: true,
      missing: [],
      corrupted: [],
      unexpected: []
    };
    if (result.digest == null)
    {
      result.verified = false;
      result.ok = false;
    }
    if (manifest.digest != null && result.digest != manifest.digest) result.digestMatches = false;
    if (expectedDigest != null && result.digest != expectedDigest.toLowerCase()) result.digestMatches = false;
    final names:Array<String> = [for (name in parser.centralDirectoryRecords.keys()) if (!name.endsWith('/') && name != MANIFEST) name];
    for (mod in manifest.mods)
    {
      if (mod.hashes == null) continue;
      final prefix:String = '${mod.folder}/';
      for (relative => expected in mod.hashes)
      {
        final name:String = prefix + relative;
        if (!parser.centralDirectoryRecords.exists(name))
        {
          result.missing.push(name);
          continue;
        }
        final data:Null<Bytes> = try readEntry(parser, name) catch (e:Dynamic) null;
        if (data == null || hash(data) != expected) result.corrupted.push(name);
      }
      for (name in names)
        if (name.startsWith(prefix) && !mod.hashes.exists(name.substr(prefix.length))) result.unexpected.push(name);
    }
    result.ok = result.verified && result.digestMatches && result.missing.length == 0 && result.corrupted.length == 0 && result.unexpected.length == 0;
    return result;
  }

  static function readEntry(parser:ZipParser, name:String):Bytes
  {
    final record = parser.centralDirectoryRecords.get(name);
    if (record != null && record.uncompressedSize == 0) return Bytes.alloc(0);
    final header = parser.getLocalFileHeaderOf(name);
    if (header == null) throw 'Missing $name';
    try
    {
      final bytes:Bytes = header.compressedSize == 0 ? Bytes.alloc(0) : header.readData();
      header.cleanupFileHandle();
      return bytes;
    }
    catch (e:Dynamic)
    {
      header.cleanupFileHandle();
      throw e;
    }
  }

  static function makeEntry(name:String, data:Bytes, time:Date, compressLevel:Int):Entry
  {
    final entry:Entry = {
      fileName: name,
      fileSize: data.length,
      fileTime: time,
      compressed: false,
      dataSize: data.length,
      data: data,
      crc32: haxe.crypto.Crc32.make(data)
    };
    final extension:String = Path.extension(name).toLowerCase();
    if (compressLevel > 0 && data.length > 64 && !['png', 'jpg', 'jpeg', 'ogg', 'mp3', 'mp4', 'webm', 'zip', 'astc', 'webp', 'gif'].contains(extension))
    {
      try
      {
        haxe.zip.Tools.compress(entry, compressLevel);
        if (entry.dataSize >= data.length) restore(entry, data);
      }
      catch (e:Dynamic)
      {
        restore(entry, data);
      }
    }
    return entry;
  }

  static inline function restore(entry:Entry, data:Bytes):Void
  {
    entry.compressed = false;
    entry.data = data;
    entry.dataSize = data.length;
  }

  static function readMeta(dir:String):Dynamic
  {
    if (FileSystem.exists('$dir/${ModManifest.file}'))
    {
      final manifest:ModManifest = ModManifest.parse(File.getContent('$dir/${ModManifest.file}'));
      if (manifest.readable) return manifest.toMetadata(Path.withoutDirectory(dir));
    }
    for (file in ['_polymod_meta.json', 'pack.json'])
    {
      if (!FileSystem.exists('$dir/$file')) continue;
      final data:Dynamic = try Json.parse(File.getContent('$dir/$file')) catch (e:Dynamic) null;
      if (data != null)
      {
        if (data.title == null && data.name != null) data.title = data.name;
        if (data.mod_version == null && data.version != null) data.mod_version = data.version;
        return data;
      }
    }
    return null;
  }

  static function safeName(name:String):Null<String>
  {
    if (name == null) return null;
    final trimmed:String = name.trim();
    if (trimmed.length == 0 || trimmed == '.' || trimmed == '..' || trimmed.startsWith('.') || ~/[\/\\:*?"<>|]/.match(trimmed)) return null;
    return trimmed;
  }

  static function safeRelative(name:String):Null<String>
  {
    final path:String = name.replace('\\', '/');
    if (path.startsWith('/') || ~/^[A-Za-z]:/.match(path)) return null;
    for (part in path.split('/'))
      if (part == '..') return null;
    return path;
  }

  static function makeFolder(path:String):Void
  {
    if (path.length > 0 && !FileSystem.exists(path)) FileSystem.createDirectory(path);
  }

  static function removeTree(path:String):Void
  {
    if (!FileSystem.exists(path)) return;
    if (!FileSystem.isDirectory(path))
    {
      FileSystem.deleteFile(path);
      return;
    }
    for (name in FileSystem.readDirectory(path))
      removeTree('$path/$name');
    FileSystem.deleteDirectory(path);
  }
}
#end
