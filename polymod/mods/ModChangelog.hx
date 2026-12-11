package polymod.mods;

#if sys
import haxe.Json;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

typedef ModChangelogSection =
{
  var title:String;
  var items:Array<String>;
}

typedef ModChangelogEntry =
{
  var version:String;
  var date:Null<String>;
  var notes:Array<String>;
  var sections:Array<ModChangelogSection>;
}

class ModChangelog
{
  public static var seenPath:String = 'mods/_polymod_changelog.json';

  public static final FILE_NAMES:Array<String> = ['CHANGELOG.md', 'changelog.md', 'CHANGES.md', 'changelog.txt'];

  static var seenData:Null<Map<String, String>> = null;

  static final VERSION_HEADING:EReg = ~/^#{1,3}\s*\[?v?([0-9][0-9A-Za-z.+\-]*)\]?(?:\s*[-–—(]\s*([^)]*)\)?)?\s*$/;

  static final SECTION_HEADING:EReg = ~/^#{2,4}\s+(.+?)\s*$/;

  static final UNRELEASED:EReg = ~/^#{1,3}\s*\[?unreleased/i;

  static final ITEM:EReg = ~/^\s*[-*+]\s+(.+)$/;

  public static function find(dir:String):Null<String>
  {
    for (name in FILE_NAMES)
    {
      final path:String = Path.join([dir, name]);
      if (FileSystem.exists(path) && !FileSystem.isDirectory(path)) return path;
    }
    return null;
  }

  public static function read(dir:String):Array<ModChangelogEntry>
  {
    final path:Null<String> = find(dir);
    if (path == null) return [];
    try
    {
      return parse(File.getContent(path));
    }
    catch (_:Dynamic)
    {
      return [];
    }
  }

  public static function parse(text:String):Array<ModChangelogEntry>
  {
    final entries:Array<ModChangelogEntry> = [];
    var current:Null<ModChangelogEntry> = null;
    var section:Null<ModChangelogSection> = null;
    var lastItem:Null<{list:Array<String>, index:Int}> = null;

    for (rawLine in text.split('\n'))
    {
      final line:String = StringTools.rtrim(rawLine);
      if (line.length == 0)
      {
        lastItem = null;
        continue;
      }
      if (UNRELEASED.match(line))
      {
        current = null;
        section = null;
        lastItem = null;
        continue;
      }
      if (VERSION_HEADING.match(line))
      {
        final date:Null<String> = VERSION_HEADING.matched(2);
        current = {
          version: VERSION_HEADING.matched(1),
          date: date != null && StringTools.trim(date).length > 0 ? StringTools.trim(date) : null,
          notes: [],
          sections: []
        };
        entries.push(current);
        section = null;
        lastItem = null;
        continue;
      }
      if (current == null) continue;
      if (SECTION_HEADING.match(line))
      {
        section = {title: SECTION_HEADING.matched(1), items: []};
        current.sections.push(section);
        lastItem = null;
        continue;
      }
      final list:Array<String> = section != null ? section.items : current.notes;
      if (ITEM.match(line) && !StringTools.startsWith(rawLine, '    ') && !StringTools.startsWith(rawLine, '\t'))
      {
        list.push(StringTools.trim(ITEM.matched(1)));
        lastItem = {list: list, index: list.length - 1};
      }
      else if (lastItem != null)
      {
        final target:Array<String> = lastItem.list;
        final trimmed:String = StringTools.trim(ITEM.match(line) ? '- ' + ITEM.matched(1) : line);
        target[lastItem.index] += (StringTools.startsWith(trimmed, '- ') ? '\n  ' : ' ') + trimmed;
      }
      else
      {
        list.push(StringTools.trim(line));
      }
    }
    return entries;
  }

  public static function compareVersions(a:String, b:String):Int
  {
    final va:{main:Array<String>, pre:Array<String>} = splitVersion(a);
    final vb:{main:Array<String>, pre:Array<String>} = splitVersion(b);
    final mainResult:Int = compareParts(va.main, vb.main, '0');
    if (mainResult != 0) return mainResult;
    if (va.pre.length == 0 || vb.pre.length == 0) return va.pre.length == vb.pre.length ? 0 : (va.pre.length == 0 ? 1 : -1);
    return compareParts(va.pre, vb.pre, '');
  }

  static function compareParts(pa:Array<String>, pb:Array<String>, filler:String):Int
  {
    final count:Int = pa.length > pb.length ? pa.length : pb.length;
    for (i in 0...count)
    {
      final x:String = i < pa.length ? pa[i] : filler;
      final y:String = i < pb.length ? pb[i] : filler;
      final nx:Null<Int> = Std.parseInt(x);
      final ny:Null<Int> = Std.parseInt(y);
      final result:Int = if (nx != null && ny != null && '$nx' == x && '$ny' == y) (nx < ny ? -1 : (nx > ny ? 1 : 0)) else Reflect.compare(x, y);
      if (result != 0) return result;
    }
    return 0;
  }

  static function splitVersion(v:String):{main:Array<String>, pre:Array<String>}
  {
    var core:String = StringTools.startsWith(v, 'v') ? v.substr(1) : v;
    final plus:Int = core.indexOf('+');
    if (plus >= 0) core = core.substr(0, plus);
    final dash:Int = core.indexOf('-');
    return {
      main: (dash >= 0 ? core.substr(0, dash) : core).split('.'),
      pre: dash >= 0 ? core.substr(dash + 1).split('.') : []
    };
  }

  public static function between(entries:Array<ModChangelogEntry>, ?fromExclusive:String, ?toInclusive:String):Array<ModChangelogEntry>
  {
    return entries.filter(e -> (fromExclusive == null || compareVersions(e.version, fromExclusive) > 0)
      && (toInclusive == null || compareVersions(e.version, toInclusive) <= 0));
  }

  public static function latest(entries:Array<ModChangelogEntry>):Null<ModChangelogEntry>
  {
    var best:Null<ModChangelogEntry> = null;
    for (entry in entries)
      if (best == null || compareVersions(entry.version, best.version) > 0) best = entry;
    return best;
  }

  public static function seenVersion(modId:String):Null<String>
  {
    return seen().get(modId);
  }

  public static function unseen(modId:String, dir:String, ?currentVersion:String):Array<ModChangelogEntry>
  {
    final last:Null<String> = seenVersion(modId);
    if (last == null) return [];
    return between(read(dir), last, currentVersion);
  }

  public static function hasUnseen(modId:String, dir:String, ?currentVersion:String):Bool
  {
    return unseen(modId, dir, currentVersion).length > 0;
  }

  public static function markSeen(modId:String, version:String):Void
  {
    seen().set(modId, version);
    save();
  }

  public static function forget(modId:String):Void
  {
    if (seen().remove(modId)) save();
  }

  public static function format(entries:Array<ModChangelogEntry>):String
  {
    final buf:StringBuf = new StringBuf();
    for (i => entry in entries)
    {
      if (i > 0) buf.add('\n');
      buf.add('v${entry.version}' + (entry.date != null ? ' (${entry.date})' : '') + '\n');
      for (note in entry.notes)
        buf.add('  $note\n');
      for (section in entry.sections)
      {
        buf.add('  ${section.title}\n');
        for (item in section.items)
          buf.add('    - $item\n');
      }
    }
    return buf.toString();
  }

  static function seen():Map<String, String>
  {
    if (seenData != null) return seenData;
    final data:Map<String, String> = [];
    seenData = data;
    try
    {
      if (FileSystem.exists(seenPath))
      {
        final raw:Dynamic = Json.parse(File.getContent(seenPath));
        for (key in Reflect.fields(raw))
        {
          final value:Dynamic = Reflect.field(raw, key);
          if (value != null) data.set(key, Std.string(value));
        }
      }
    }
    catch (_:Dynamic) {}
    return data;
  }

  static function save():Void
  {
    try
    {
      final out:Dynamic = {};
      for (key => value in seen())
        Reflect.setField(out, key, value);
      final dir:String = Path.directory(seenPath);
      if (dir.length > 0 && !FileSystem.exists(dir)) FileSystem.createDirectory(dir);
      File.saveContent(seenPath, Json.stringify(out, null, '  '));
    }
    catch (_:Dynamic) {}
  }
}
#end
