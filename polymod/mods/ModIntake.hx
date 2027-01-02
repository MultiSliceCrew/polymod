package polymod.mods;

import polymod.Polymod.ModMetadata;
import polymod.util.VersionUtil;

using StringTools;

enum abstract ModRelation(String) to String
{
  var NEW = 'new';

  var UPDATE = 'update';

  var SAME = 'same';

  var OLDER = 'older';

  var OTHER = 'other';
}

typedef ModNeed =
{
  var id:String;

  var rule:String;

  var installed:Null<String>;
}

typedef ModIntakeReport =
{
  var mod:ModMetadata;

  var relation:ModRelation;

  var installed:Null<ModMetadata>;

  var folder:String;

  var replace:Bool;

  var keep:Array<String>;

  var missing:Array<ModNeed>;

  var wrongVersion:Array<ModNeed>;

  var incompatible:Array<ModMetadata>;

  var wrongApi:Bool;
}

@:nullSafety(Off)
class ModIntake
{
  public static var apiVersionRule:Null<thx.semver.VersionRule> = null;

  public static var keepAlways:Array<String> = [];

  public static function read(text:Null<String>, file:String, folder:String):Null<ModMetadata>
  {
    if (text == null || text.trim().length == 0) return null;
    var source:String = text;
    if (file.toLowerCase() == ModManifest.file)
    {
      final manifest:ModManifest = ModManifest.parse(text);
      if (!manifest.readable) return null;
      source = haxe.Json.stringify(manifest.toMetadata(folder));
    }
    final result:Null<ModMetadata> = ModMetadata.fromJsonStr(source);
    if (result == null) return null;
    if (result.id == null || result.id.length == 0) result.id = folder;
    if (result.title == null || result.title.length == 0) result.title = folder;
    result.dirName = folder;
    return result;
  }

  public static function check(mod:ModMetadata, folder:String, installed:Array<ModMetadata>, ?enabled:Array<String>):ModIntakeReport
  {
    final twin:Null<ModMetadata> = findTwin(mod, folder, installed);
    final target:String = twin == null ? folder : folderOf(twin);
    final report:ModIntakeReport = {
      mod: mod,
      relation: NEW,
      installed: twin,
      folder: target,
      replace: twin != null,
      keep: keptBy(mod, twin),
      missing: [],
      wrongVersion: [],
      incompatible: [],
      wrongApi: apiVersionRule != null && mod.apiVersion != null && !VersionUtil.match(mod.apiVersion, apiVersionRule)
    };
    if (twin != null)
    {
      final order:Int = compareVersions(mod, twin);
      report.relation = order > 0 ? UPDATE : (order < 0 ? OLDER : SAME);
    }
    else
    {
      for (other in installed)
        if (folderOf(other).toLowerCase() == folder.toLowerCase()) report.relation = OTHER;
    }
    if (mod.dependencies != null)
    {
      for (id => rule in mod.dependencies)
      {
        final found:Null<ModMetadata> = byId(id, installed);
        final need:ModNeed = {id: id, rule: Std.string(rule), installed: found == null ? null : Std.string(found.modVersion)};
        if (found == null) report.missing.push(need);
        else if (rule != null && found.modVersion != null && !VersionUtil.match(found.modVersion, rule)) report.wrongVersion.push(need);
      }
    }
    for (other in installed)
    {
      if (other == twin || enabled != null && !enabled.contains(other.id)) continue;
      if (lists(mod.incompatible, other) || lists(other.incompatible, mod)) report.incompatible.push(other);
    }
    return report;
  }

  public static function findTwin(mod:ModMetadata, folder:String, installed:Array<ModMetadata>):Null<ModMetadata>
  {
    final declared:Bool = mod.id != null && mod.id.length > 0 && mod.id != folder;
    if (declared)
    {
      final found:Null<ModMetadata> = byId(mod.id, installed);
      if (found != null) return found;
    }
    final page:String = plainPage(mod.homepage);
    final name:String = plain(mod.title);
    var best:Null<ModMetadata> = null;
    var bestScore:Int = 0;
    for (other in installed)
    {
      final sameName:Bool = name.length > 0 && plain(other.title) == name;
      final samePage:Bool = page.length > 0 && plainPage(other.homepage) == page;
      final sameFolder:Bool = folderOf(other).toLowerCase() == folder.toLowerCase();
      var score:Int = 0;
      if (sameName && sharesAuthor(mod, other)) score = 3;
      else if (samePage && (sameName || sameFolder)) score = 3;
      else if (sameName && sameFolder) score = 2;
      if (score > 0 && sameFolder) score++;
      if (score > bestScore)
      {
        best = other;
        bestScore = score;
      }
    }
    return best;
  }

  public static function summary(report:ModIntakeReport):Array<String>
  {
    final lines:Array<String> = [];
    final now:String = report.installed == null ? '' : Std.string(report.installed.modVersion);
    switch (report.relation)
    {
      case UPDATE: lines.push('Updates $now to ${report.mod.modVersion}.');
      case SAME: lines.push('Version $now is already installed.');
      case OLDER: lines.push('Older than the version that is installed ($now).');
      case OTHER: lines.push('Another mod uses the folder "${report.folder}".');
      case NEW:
    }
    for (need in report.missing)
      lines.push('Needs "${need.id}", which is not installed.');
    for (need in report.wrongVersion)
      lines.push('Needs "${need.id}" ${need.rule}, and ${need.installed} is installed.');
    for (other in report.incompatible)
      lines.push('Does not work together with "${other.title}".');
    if (report.wrongApi) lines.push('Made for another version of the game (${report.mod.apiVersion}).');
    return lines;
  }

  public static function compareVersions(a:ModMetadata, b:ModMetadata):Int
  {
    return ModUpdates.compare(a.modVersion == null ? '0.0.0' : Std.string(a.modVersion), b.modVersion == null ? '0.0.0' : Std.string(b.modVersion));
  }

  static function keptBy(mod:ModMetadata, twin:Null<ModMetadata>):Array<String>
  {
    final result:Array<String> = [];
    if (twin == null) return result;
    for (list in [keepAlways, mod.keep, twin.keep])
    {
      for (path in list ?? [])
      {
        final clean:String = haxe.io.Path.removeTrailingSlashes(haxe.io.Path.normalize(path));
        if (clean.length == 0 || clean == '.' || clean.startsWith('/') || clean.indexOf(':') >= 0 || clean.split('/').contains('..')) continue;
        if (!result.contains(clean)) result.push(clean);
      }
    }
    return result;
  }

  static function lists(ids:Null<Array<String>>, mod:ModMetadata):Bool
  {
    return ids != null && (ids.contains(mod.id) || ids.contains(folderOf(mod)));
  }

  static function byId(id:String, mods:Array<ModMetadata>):Null<ModMetadata>
  {
    for (mod in mods)
      if (mod.id == id || folderOf(mod) == id) return mod;
    return null;
  }

  static function folderOf(mod:ModMetadata):String
  {
    return mod.dirName == null || mod.dirName.length == 0 ? mod.id : mod.dirName;
  }

  static function sharesAuthor(a:ModMetadata, b:ModMetadata):Bool
  {
    final left:Array<String> = people(a);
    final right:Array<String> = people(b);
    if (left.length == 0 && right.length == 0) return true;
    for (name in left)
      if (right.contains(name)) return true;
    return false;
  }

  static function people(mod:ModMetadata):Array<String>
  {
    return [for (person in mod.contributors ?? []) if (person != null && plain(person.name).length > 0) plain(person.name)];
  }

  static function plain(text:Null<String>):String
  {
    return text == null ? '' : ~/[\s_\-.:'"!?()\[\]]+/g.replace(text.toLowerCase(), '');
  }

  static function plainPage(url:Null<String>):String
  {
    if (url == null) return '';
    var result:String = ~/^https?:\/\/(www\.)?/.replace(url.trim().toLowerCase(), '');
    result = ~/[?#].*$/.replace(result, '');
    while (result.endsWith('/'))
      result = result.substr(0, result.length - 1);
    return result.indexOf('/') < 0 ? '' : result;
  }
}
