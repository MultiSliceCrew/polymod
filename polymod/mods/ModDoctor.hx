package polymod.mods;

#if sys
import haxe.io.Path;
import sys.FileSystem;

enum ModDoctorIssue
{
  Duplicate(paths:Array<String>, size:Float);
  AtlasMissingImage(path:String);
  AtlasMissingData(path:String);
  EmptyFile(path:String);
  EmptyFolder(path:String);
  CaseClash(paths:Array<String>);
  LongPath(path:String);
  OddCharacters(path:String);
}

typedef ModDoctorReport =
{
  var issues:Array<ModDoctorIssue>;
  var files:Int;
  var size:Float;
  var reclaimable:Float;
}

class ModDoctor
{
  public static var maxPathLength:Int = 200;

  public static function check(dir:String, findDuplicates:Bool = true):ModDoctorReport
  {
    final files:Array<String> = ModFingerprint.files(dir);
    final issues:Array<ModDoctorIssue> = [];
    final sizes:Map<String, Float> = [];
    var total:Float = 0;
    final lowerSet:Map<String, Array<String>> = [];

    for (relative in files)
    {
      final size:Float = try FileSystem.stat(Path.join([dir, relative])).size catch (_:Dynamic) 0;
      sizes.set(relative, size);
      total += size;
      final lower:String = relative.toLowerCase();
      if (!lowerSet.exists(lower)) lowerSet.set(lower, []);
      lowerSet.get(lower).push(relative);
      if (size == 0) issues.push(EmptyFile(relative));
      if (relative.length > maxPathLength) issues.push(LongPath(relative));
      if (~/[^A-Za-z0-9 _.\/()\[\]'&,+!#@-]/.match(relative)) issues.push(OddCharacters(relative));
    }

    for (paths in lowerSet)
      if (paths.length > 1) issues.push(CaseClash(paths));

    final present:Map<String, Bool> = [for (relative in files) relative.toLowerCase() => true];
    for (relative in files)
    {
      final extension:String = Path.extension(relative).toLowerCase();
      final base:String = Path.withoutExtension(relative).toLowerCase();
      if (extension == 'xml' && isAtlasXml(dir, relative) && !present.exists(base + '.png')) issues.push(AtlasMissingImage(relative));
      if (extension == 'png' && StringTools.contains(relative.toLowerCase(), 'characters/') && !present.exists(base + '.xml')
        && !present.exists(base + '.txt') && !present.exists(base + '.json') && !present.exists(Path.directory(relative).toLowerCase() + '/animation.json'))
        issues.push(AtlasMissingData(relative));
    }

    emptyFolders(dir, '', issues, 0);

    var reclaimable:Float = 0;
    if (findDuplicates)
    {
      final bySize:Map<String, Array<String>> = [];
      for (relative => size in sizes)
      {
        if (size <= 0) continue;
        final sizeKey:String = Std.string(size);
        if (!bySize.exists(sizeKey)) bySize.set(sizeKey, []);
        bySize.get(sizeKey).push(relative);
      }
      for (sizeKey => group in bySize)
      {
        if (group.length < 2) continue;
        final byHash:Map<String, Array<String>> = [];
        for (relative in group)
        {
          final hash:String = ModFingerprint.hashFile(Path.join([dir, relative]), sizes.get(relative));
          if (hash == '' || StringTools.startsWith(hash, 'size:')) continue;
          if (!byHash.exists(hash)) byHash.set(hash, []);
          byHash.get(hash).push(relative);
        }
        for (same in byHash)
        {
          if (same.length < 2) continue;
          same.sort(Reflect.compare);
          final size:Float = sizes.get(same[0]);
          issues.push(Duplicate(same, size));
          reclaimable += size * (same.length - 1);
        }
      }
    }

    return {
      issues: issues,
      files: files.length,
      size: total,
      reclaimable: reclaimable
    };
  }

  public static function describe(issue:ModDoctorIssue):String
  {
    return switch (issue)
    {
      case Duplicate(paths, size): 'Same file ${paths.length} times (${ModAssets.formatBytes(size)} each): ${paths.join(', ')}';
      case AtlasMissingImage(path): 'Atlas without its image: $path';
      case AtlasMissingData(path): 'Character image without atlas data: $path';
      case EmptyFile(path): 'Empty file: $path';
      case EmptyFolder(path): 'Empty folder: $path';
      case CaseClash(paths): 'Names that only differ in case, which breaks on Android and Linux: ${paths.join(', ')}';
      case LongPath(path): 'Path too long for some systems: $path';
      case OddCharacters(path): 'Unusual characters in the name: $path';
    }
  }

  public static function isSerious(issue:ModDoctorIssue):Bool
  {
    return switch (issue)
    {
      case AtlasMissingImage(_), CaseClash(_), LongPath(_): true;
      default: false;
    }
  }

  public static function summary(report:ModDoctorReport):String
  {
    final lines:Array<String> = ['${report.files} files, ${ModAssets.formatBytes(report.size)}, ${report.issues.length} issues'];
    if (report.reclaimable > 0) lines.push('Duplicates take ${ModAssets.formatBytes(report.reclaimable)}');
    for (issue in report.issues)
      lines.push((isSerious(issue) ? '! ' : '- ') + describe(issue));
    return lines.join('\n');
  }

  static function isAtlasXml(dir:String, relative:String):Bool
  {
    try
    {
      final input = sys.io.File.read(Path.join([dir, relative]), false);
      final head:String = input.read(Std.int(Math.min(512, FileSystem.stat(Path.join([dir, relative])).size))).toString();
      input.close();
      return StringTools.contains(head, 'TextureAtlas');
    }
    catch (_:Dynamic)
    {
      return false;
    }
  }

  static function emptyFolders(root:String, prefix:String, issues:Array<ModDoctorIssue>, depth:Int):Bool
  {
    if (depth > 32) return false;
    final dir:String = prefix.length > 0 ? Path.join([root, prefix]) : root;
    final entries:Array<String> = try FileSystem.readDirectory(dir) catch (_:Dynamic) [];
    var hasFiles:Bool = false;
    for (entry in entries)
    {
      if (ModLayout.isJunk(entry)) continue;
      final relative:String = prefix.length > 0 ? '$prefix/$entry' : entry;
      if (FileSystem.isDirectory(Path.join([root, relative])))
      {
        if (emptyFolders(root, relative, issues, depth + 1)) hasFiles = true;
      }
      else
        hasFiles = true;
    }
    if (!hasFiles && prefix.length > 0) issues.push(EmptyFolder(prefix));
    return hasFiles;
  }
}
#end
