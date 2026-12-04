package polymod.mods;

import polymod.Polymod;

enum abstract ModSortKey(String) from String to String
{
  var TITLE = 'title';
  var ID = 'id';
  var AUTHOR = 'author';
  var VERSION = 'version';
}

typedef ModSearchResult =
{
  var mod:ModMetadata;
  var score:Float;
  var field:String;
}

class ModSearch
{
  public static function score(query:String, text:Null<String>):Float
  {
    if (text == null || text.length == 0) return 0;
    final q:String = normalize(query);
    final t:String = normalize(text);
    if (q.length == 0) return 1;
    if (t == q) return 100;
    if (StringTools.startsWith(t, q)) return 80 - Math.min(20, t.length - q.length);
    final index:Int = t.indexOf(q);
    if (index >= 0)
    {
      final wordStart:Bool = index > 0 && t.charAt(index - 1) == ' ';
      return (wordStart ? 60 : 45) - Math.min(15, index);
    }

    var qi:Int = 0;
    var streak:Int = 0;
    var total:Float = 0;
    var last:Int = -2;
    for (ti in 0...t.length)
    {
      if (qi >= q.length) break;
      if (t.charAt(ti) != q.charAt(qi)) continue;
      streak = ti == last + 1 ? streak + 1 : 1;
      total += streak;
      if (ti == 0 || t.charAt(ti - 1) == ' ') total += 2;
      last = ti;
      qi++;
    }
    if (qi < q.length) return 0;
    return Math.min(40, total / q.length * 8);
  }

  public static function match(mod:ModMetadata, query:String):Null<ModSearchResult>
  {
    if (mod == null) return null;
    var best:Float = 0;
    var field:String = '';
    final fields:Array<{name:String, text:Null<String>, weight:Float}> = [
      {name: 'title', text: mod.title, weight: 1},
      {name: 'id', text: mod.id, weight: 0.9},
      {name: 'author', text: authorsOf(mod), weight: 0.7},
      {name: 'description', text: mod.description, weight: 0.4}
    ];
    for (entry in fields)
    {
      final value:Float = score(query, entry.text) * entry.weight;
      if (value > best)
      {
        best = value;
        field = entry.name;
      }
    }
    return best > 0 ? {mod: mod, score: best, field: field} : null;
  }

  public static function search(mods:Array<ModMetadata>, query:String, limit:Int = -1):Array<ModSearchResult>
  {
    final results:Array<ModSearchResult> = [];
    for (mod in mods)
    {
      final result:Null<ModSearchResult> = match(mod, query);
      if (result != null) results.push(result);
    }
    results.sort((a, b) -> a.score == b.score ? compareText(a.mod.title, b.mod.title) : (a.score > b.score ? -1 : 1));
    if (limit >= 0 && results.length > limit) results.resize(limit);
    return results;
  }

  public static function filter(mods:Array<ModMetadata>, query:String):Array<ModMetadata>
  {
    if (normalize(query).length == 0) return mods.copy();
    return [for (result in search(mods, query)) result.mod];
  }

  public static function sort(mods:Array<ModMetadata>, key:ModSortKey = TITLE, descending:Bool = false):Array<ModMetadata>
  {
    final result:Array<ModMetadata> = mods.copy();
    result.sort((a, b) ->
    {
      final value:Int = switch (key)
      {
        case ID: compareText(a.id, b.id);
        case AUTHOR: compareText(authorsOf(a), authorsOf(b));
        case VERSION: compareVersion(a, b);
        default: compareText(a.title ?? a.id, b.title ?? b.id);
      }
      return descending ? -value : value;
    });
    return result;
  }

  public static function authorsOf(mod:ModMetadata):String
  {
    if (mod == null) return '';
    final names:Array<String> = [];
    if (mod.contributors != null) for (contributor in mod.contributors)
      if (contributor != null && contributor.name != null && !names.contains(contributor.name)) names.push(contributor.name);
    return names.join(', ');
  }

  static function compareVersion(a:ModMetadata, b:ModMetadata):Int
  {
    if (a.modVersion == null || b.modVersion == null) return a.modVersion == null ? (b.modVersion == null ? 0 : -1) : 1;
    if (a.modVersion == b.modVersion) return 0;
    return a.modVersion < b.modVersion ? -1 : 1;
  }

  static function compareText(a:Null<String>, b:Null<String>):Int
  {
    final x:String = normalize(a ?? '');
    final y:String = normalize(b ?? '');
    return x < y ? -1 : (x > y ? 1 : 0);
  }

  public static function normalize(text:String):String
  {
    final buf:StringBuf = new StringBuf();
    var space:Bool = false;
    for (i in 0...text.length)
    {
      final c:String = text.charAt(i).toLowerCase();
      if (c == ' ' || c == '_' || c == '-' || c == '.' || c == '\t')
      {
        if (!space && buf.length > 0) buf.add(' ');
        space = true;
      }
      else
      {
        buf.add(c);
        space = false;
      }
    }
    return StringTools.trim(buf.toString());
  }
}
