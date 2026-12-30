package polymod.mods;

#if sys
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using StringTools;

typedef ModUnusedAsset =
{
  var path:String;
  var size:Float;
}

typedef ModUnusedReport =
{
  var assets:Int;
  var unused:Array<ModUnusedAsset>;
  var unusedBytes:Float;
  var scannedTextFiles:Int;
}

class ModUnusedAssets
{
  public static var assetExtensions:Array<String> = ['png', 'jpg', 'jpeg', 'astc', 'ktx', 'ogg', 'mp3', 'wav', 'flac', 'mp4', 'webm', 'ttf', 'otf', 'xml', 'txt', 'json', 'frag', 'vert', 'fnt'];

  public static var textExtensions:Array<String> = ['json', 'xml', 'txt', 'lua', 'hx', 'hxc', 'hxs', 'hscript', 'ms', 'mss', 'py', 'frag', 'vert', 'fnt', 'ini', 'yaml', 'yml', 'csv', 'jsonc'];

  public static var alwaysUsed:Array<String> = ['mod.json', 'icon.png', 'art/', 'docs/', 'source/', 'tests/', '_polymod_meta.json', '_polymod_icon.png', 'pack.json', 'pack.png', 'readme.txt', 'credits.txt', 'license.txt', 'changelog.txt', 'data/', 'songs/', 'music/', 'weeks/', 'characters/', 'stages/', 'scripts/', 'shaders/', 'custom_events/', 'custom_notetypes/', 'fonts/', 'lang/', 'locales/'];

  public static var maxTextBytes:Float = 4 * 1024 * 1024;

  public static function scan(dir:String):ModUnusedReport
  {
    final report:ModUnusedReport = {assets: 0, unused: [], unusedBytes: 0, scannedTextFiles: 0};
    if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) return report;
    final files:Array<String> = [];
    collect(dir, '', files);
    final haystack:StringBuf = new StringBuf();
    for (file in files)
    {
      if (!textExtensions.contains(Path.extension(file).toLowerCase())) continue;
      final full:String = Path.join([dir, file]);
      try
      {
        if (FileSystem.stat(full).size > maxTextBytes) continue;
        haystack.add(File.getContent(full).toLowerCase().replace('\\', '/'));
        haystack.add('\n');
        report.scannedTextFiles++;
      }
      catch (_:Dynamic) {}
    }
    final text:String = haystack.toString();
    final siblings:Map<String, Bool> = [for (file in files) Path.withoutExtension(file).toLowerCase() => true];
    for (file in files)
    {
      final lower:String = file.toLowerCase();
      final extension:String = Path.extension(lower);
      if (!assetExtensions.contains(extension)) continue;
      if (isAlwaysUsed(lower)) continue;
      report.assets++;
      if (isReferenced(lower, text, siblings, files)) continue;
      var size:Float = 0;
      try
      {
        size = FileSystem.stat(Path.join([dir, file])).size;
      }
      catch (_:Dynamic) {}
      report.unused.push({path: file, size: size});
      report.unusedBytes += size;
    }
    report.unused.sort((a, b) -> a.size > b.size ? -1 : (a.size < b.size ? 1 : 0));
    return report;
  }

  static function isAlwaysUsed(lower:String):Bool
  {
    for (entry in alwaysUsed)
    {
      if (entry.endsWith('/') ? lower.startsWith(entry) : lower == entry) return true;
    }
    return false;
  }

  static function isReferenced(lower:String, text:String, siblings:Map<String, Bool>, files:Array<String>):Bool
  {
    final extension:String = Path.extension(lower);
    final stem:String = Path.withoutExtension(lower);
    if ((extension == 'xml' || extension == 'txt' || extension == 'json' || extension == 'fnt') && hasImagePartner(stem, files)) return true;
    if (extension == 'png' && (siblings.exists(stem) && hasDataPartner(stem, files)))
    {
      if (contains(text, stem) || contains(text, trimRoot(stem))) return true;
    }
    if (contains(text, lower) || contains(text, stem)) return true;
    final trimmed:String = trimRoot(stem);
    if (trimmed != stem && contains(text, trimmed)) return true;
    final fileName:String = Path.withoutDirectory(stem);
    return fileName.length >= 3 && containsWord(text, fileName);
  }

  static function hasImagePartner(stem:String, files:Array<String>):Bool
  {
    for (file in files)
    {
      final lower:String = file.toLowerCase();
      if (Path.withoutExtension(lower) == stem && ['png', 'jpg', 'jpeg', 'astc'].contains(Path.extension(lower))) return true;
    }
    return false;
  }

  static function hasDataPartner(stem:String, files:Array<String>):Bool
  {
    for (file in files)
    {
      final lower:String = file.toLowerCase();
      if (Path.withoutExtension(lower) == stem && ['xml', 'txt', 'json'].contains(Path.extension(lower))) return true;
    }
    return false;
  }

  static function trimRoot(stem:String):String
  {
    for (root in ['images/', 'sounds/', 'music/', 'videos/', 'fonts/', 'shared/images/', 'assets/images/', 'assets/'])
      if (stem.startsWith(root)) return stem.substr(root.length);
    return stem;
  }

  static inline function contains(text:String, needle:String):Bool
  {
    return needle.length > 0 && text.indexOf(needle) >= 0;
  }

  static function containsWord(text:String, word:String):Bool
  {
    var index:Int = text.indexOf(word);
    while (index >= 0)
    {
      final before:Int = index == 0 ? 0 : text.charCodeAt(index - 1);
      final after:Int = index + word.length >= text.length ? 0 : text.charCodeAt(index + word.length);
      if (!isNameChar(before) && !isNameChar(after)) return true;
      index = text.indexOf(word, index + 1);
    }
    return false;
  }

  static inline function isNameChar(code:Int):Bool
  {
    return (code >= 'a'.code && code <= 'z'.code) || (code >= '0'.code && code <= '9'.code) || code == '_'.code || code == '-'.code;
  }

  static function collect(root:String, relative:String, out:Array<String>):Void
  {
    final full:String = relative == '' ? root : Path.join([root, relative]);
    for (name in FileSystem.readDirectory(full))
    {
      if (ModLayout.isJunk(name) || name == '_polymod_originals' || name == '_polymod_textures.json') continue;
      final child:String = relative == '' ? name : '$relative/$name';
      if (FileSystem.isDirectory(Path.join([root, child]))) collect(root, child, out);
      else
        out.push(child);
    }
  }

  public static function moveToFolder(dir:String, report:ModUnusedReport, folder:String = '_unused'):Int
  {
    var moved:Int = 0;
    for (asset in report.unused)
    {
      final source:String = Path.join([dir, asset.path]);
      final target:String = Path.join([dir, folder, asset.path]);
      try
      {
        FileSystem.createDirectory(Path.directory(target));
        FileSystem.rename(source, target);
        moved++;
      }
      catch (_:Dynamic) {}
    }
    return moved;
  }
}
#end
