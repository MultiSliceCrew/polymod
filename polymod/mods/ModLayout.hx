package polymod.mods;

#if sys
import haxe.io.Path;
import polymod.Polymod;
import sys.FileSystem;
import sys.io.File;

enum ModLayoutIssue
{
  Missing(path:String);
  Empty(path:String);
  Nested(path:String, root:String);
  MissingMetadata(path:String);
  InvalidMetadata(path:String, reason:String);
  MissingIcon(path:String);
  Junk(path:String, entries:Array<String>);
}

class ModLayout
{
  public static var extraMarkers:Array<String> = [];
  public static var junkEntries:Array<String> = ['__MACOSX', '.DS_Store', 'Thumbs.db', 'desktop.ini'];
  public static var maxDepth:Int = 4;
  public static var contentFolders:Array<String> = [
    'data', 'images', 'songs', 'music', 'sounds', 'scripts', 'shared', 'weeks', 'characters', 'stages', 'fonts', 'videos', 'shaders', 'notetypes',
    'custom_events', 'custom_notetypes', 'preload', 'assets', 'mods'
  ];

  public static function markers():Array<String>
  {
    final result:Array<String> = [PolymodConfig.modMetadataFile, ModManifest.file];
    for (icon in PolymodConfig.modIconFile)
      if (!result.contains(icon)) result.push(icon);
    for (marker in extraMarkers)
      if (!result.contains(marker)) result.push(marker);
    return result;
  }

  public static function isJunk(name:String):Bool
  {
    return junkEntries.contains(name) || StringTools.startsWith(name, '._');
  }

  public static function entries(dir:String, includeJunk:Bool = false):Array<String>
  {
    if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) return [];
    final result:Array<String> = [];
    try
    {
      for (entry in FileSystem.readDirectory(dir))
        if (includeJunk || !isJunk(entry)) result.push(entry);
    }
    catch (_:Dynamic) {}
    result.sort((a, b) -> a < b ? -1 : (a > b ? 1 : 0));
    return result;
  }

  public static function hasMarker(dir:String):Bool
  {
    for (marker in markers())
      if (FileSystem.exists(Path.join([dir, marker]))) return true;
    return false;
  }

  public static function findRoot(dir:String):Null<String>
  {
    if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) return null;
    var current:String = Path.normalize(dir);
    for (_ in 0...maxDepth + 1)
    {
      if (hasMarker(current)) return current;
      final list:Array<String> = entries(current);
      if (list.length != 1) return current;
      final next:String = Path.join([current, list[0]]);
      if (!FileSystem.isDirectory(next) || contentFolders.contains(list[0].toLowerCase())) return current;
      current = next;
    }
    return current;
  }

  public static function isNested(dir:String):Bool
  {
    final root:Null<String> = findRoot(dir);
    return root != null && Path.normalize(root) != Path.normalize(dir);
  }

  public static function flatten(dir:String):Bool
  {
    final root:Null<String> = findRoot(dir);
    if (root == null) return false;
    final target:String = Path.normalize(dir);
    if (Path.normalize(root) == target) return false;

    final staging:String = '${target}.__polymod_flatten';
    if (FileSystem.exists(staging)) removeTree(staging);

    try
    {
      FileSystem.rename(root, staging);
      removeTree(target);
      FileSystem.rename(staging, target);
      return true;
    }
    catch (_:Dynamic)
    {
      if (FileSystem.exists(staging) && !FileSystem.exists(target))
      {
        try
        {
          FileSystem.rename(staging, target);
        }
        catch (_:Dynamic) {}
      }
      return false;
    }
  }

  public static function clean(dir:String, recursive:Bool = true):Int
  {
    var removed:Int = 0;
    for (entry in entries(dir, true))
    {
      final path:String = Path.join([dir, entry]);
      if (isJunk(entry))
      {
        if (FileSystem.isDirectory(path)) removeTree(path);
        else
          FileSystem.deleteFile(path);
        removed++;
      }
      else if (recursive && FileSystem.isDirectory(path))
      {
        removed += clean(path, true);
      }
    }
    return removed;
  }

  public static function check(dir:String, requireMetadata:Bool = true):Array<ModLayoutIssue>
  {
    final issues:Array<ModLayoutIssue> = [];
    if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir))
    {
      issues.push(Missing(dir));
      return issues;
    }

    final all:Array<String> = entries(dir, true);
    final junk:Array<String> = [for (entry in all) if (isJunk(entry)) entry];
    if (all.length == junk.length)
    {
      issues.push(Empty(dir));
      return issues;
    }
    if (junk.length > 0) issues.push(Junk(dir, junk));

    final root:Null<String> = findRoot(dir);
    if (root != null && Path.normalize(root) != Path.normalize(dir)) issues.push(Nested(dir, root));

    final base:String = root ?? dir;
    final metadataPath:String = Path.join([base, PolymodConfig.modMetadataFile]);
    final manifestPath:String = Path.join([base, ModManifest.file]);
    if (FileSystem.exists(manifestPath))
    {
      final manifest:ModManifest = ModManifest.parse(File.getContent(manifestPath));
      for (issue in manifest.issues)
        if (issue.serious) issues.push(InvalidMetadata(base, issue.message));
      if (!Lambda.exists(ModProject.icons, icon -> FileSystem.exists(Path.join([base, icon])))) issues.push(MissingIcon(base));
    }
    else if (!FileSystem.exists(metadataPath))
    {
      if (requireMetadata) issues.push(MissingMetadata(base));
    }
    else
    {
      try
      {
        final metadata:Null<ModMetadata> = ModMetadata.fromJsonStr(File.getContent(metadataPath));
        if (metadata == null) issues.push(InvalidMetadata(base, 'could not be parsed'));
      }
      catch (e:Dynamic)
      {
        issues.push(InvalidMetadata(base, Std.string(e)));
      }

      var hasIcon:Bool = false;
      for (icon in PolymodConfig.modIconFile)
        if (FileSystem.exists(Path.join([base, icon]))) hasIcon = true;
      if (!hasIcon) issues.push(MissingIcon(base));
    }

    return issues;
  }

  public static function repair(dir:String):Array<ModLayoutIssue>
  {
    clean(dir);
    flatten(dir);
    return check(dir, false);
  }

  public static function isFatal(issue:ModLayoutIssue):Bool
  {
    return switch (issue)
    {
      case Missing(_) | Empty(_) | InvalidMetadata(_, _): true;
      default: false;
    }
  }

  public static function describe(issue:ModLayoutIssue):String
  {
    return switch (issue)
    {
      case Missing(path): '$path does not exist';
      case Empty(path): '$path is empty';
      case Nested(path, root): 'The mod files are inside ${root.substr(Path.normalize(path).length + 1)} instead of the mod folder';
      case MissingMetadata(_): 'Missing ${ModManifest.file}';
      case InvalidMetadata(_, reason): 'The mod information is wrong: $reason';
      case MissingIcon(_): 'No mod icon';
      case Junk(_, list): 'Leftover system files: ${list.join(', ')}';
    }
  }

  public static function size(dir:String):Float
  {
    var total:Float = 0;
    for (entry in entries(dir, true))
    {
      final path:String = Path.join([dir, entry]);
      try
      {
        if (FileSystem.isDirectory(path)) total += size(path);
        else
          total += FileSystem.stat(path).size;
      }
      catch (_:Dynamic) {}
    }
    return total;
  }

  public static function removeTree(path:String):Void
  {
    if (!FileSystem.exists(path)) return;
    if (!FileSystem.isDirectory(path))
    {
      FileSystem.deleteFile(path);
      return;
    }
    for (entry in FileSystem.readDirectory(path))
      removeTree(Path.join([path, entry]));
    FileSystem.deleteDirectory(path);
  }
}
#end
