package polymod.mods;

import haxe.Json;
import polymod.Polymod.ModMetadata;

typedef ModUpdateInfo =
{
  modId:String,
  current:String,
  latest:String,
  available:Bool,
  page:String,
  download:Null<String>,
  notes:String,
  error:Null<String>
}

/**
 * Checks `updateUrl` in each mod's metadata for a newer version.
 *
 * `updateUrl` may be a GitHub repository (`https://github.com/owner/repo`), which reads its latest release,
 * or a JSON file with `version`, `url` and optional `download` and `notes` fields.
 */
class ModUpdates
{
  public static var cacheFile:String = 'mod-updates.json';

  public static var cacheHours:Float = 6;

  public static var userAgent:String = 'polymod-mod-updates';

  public static var timeoutSeconds:Float = 10;

  static var cache:Null<Map<String, {time:Float, info:ModUpdateInfo}>> = null;

  static var results:Array<{info:ModUpdateInfo, callback:ModUpdateInfo->Void}> = [];

  #if (target.threaded)
  static final resultsLock:sys.thread.Mutex = new sys.thread.Mutex();
  #end

  public static function hasUpdateUrl(mod:ModMetadata):Bool
  {
    return mod != null && mod.updateUrl != null && StringTools.trim(mod.updateUrl).length > 0;
  }

  /**
   * Checks one mod and blocks until the answer comes, or uses a recent cached answer.
   */
  public static function check(mod:ModMetadata, force:Bool = false):ModUpdateInfo
  {
    final current:String = mod.modVersion != null ? mod.modVersion.toString() : '0.0.0';
    if (!hasUpdateUrl(mod)) return result(mod.id, current, current, '', null, '', 'No updateUrl');
    if (!force)
    {
      final cached = loadCache().get(mod.id);
      if (cached != null && cached.info.current == current && Date.now().getTime() - cached.time < cacheHours * 3600000) return cached.info;
    }
    final info:ModUpdateInfo = fetch(mod.id, current, StringTools.trim(mod.updateUrl));
    if (info.error == null)
    {
      loadCache().set(mod.id, {time: Date.now().getTime(), info: info});
      saveCache();
    }
    return info;
  }

  /**
   * Checks mods on a background thread when the target has threads. Call `poll()` every frame
   * to get the callbacks on the main thread.
   */
  public static function checkAsync(mods:Array<ModMetadata>, onResult:ModUpdateInfo->Void, ?onDone:Array<ModUpdateInfo>->Void, force:Bool = false):Void
  {
    final list:Array<ModMetadata> = [for (mod in mods) if (hasUpdateUrl(mod)) mod];
    final collected:Array<ModUpdateInfo> = [];
    final collect = function(info:ModUpdateInfo):Void
    {
      collected.push(info);
      onResult(info);
      if (collected.length == list.length && onDone != null) onDone(collected);
    };
    if (list.length == 0)
    {
      if (onDone != null) onDone([]);
      return;
    }
    loadCache();
    #if (target.threaded)
    sys.thread.Thread.create(() ->
    {
      for (mod in list)
      {
        final info:ModUpdateInfo = check(mod, force);
        resultsLock.acquire();
        results.push({info: info, callback: collect});
        resultsLock.release();
      }
    });
    #else
    for (mod in list)
      collect(check(mod, force));
    #end
  }

  public static function poll():Int
  {
    #if (target.threaded)
    resultsLock.acquire();
    final ready = results;
    results = [];
    resultsLock.release();
    #else
    final ready = results;
    results = [];
    #end
    for (entry in ready)
      entry.callback(entry.info);
    return ready.length;
  }

  public static function isNewer(latest:String, current:String):Bool
  {
    return compare(latest, current) > 0;
  }

  /**
   * Compares two versions like semver: numbers first, then a release beats its pre-releases.
   */
  public static function compare(a:String, b:String):Int
  {
    final left = split(clean(a));
    final right = split(clean(b));
    for (i in 0...Std.int(Math.max(left.numbers.length, right.numbers.length)))
    {
      final x:Int = i < left.numbers.length ? left.numbers[i] : 0;
      final y:Int = i < right.numbers.length ? right.numbers[i] : 0;
      if (x != y) return x > y ? 1 : -1;
    }
    if (left.pre == right.pre) return 0;
    if (left.pre.length == 0) return 1;
    if (right.pre.length == 0) return -1;
    final leftParts:Array<String> = left.pre.split('.');
    final rightParts:Array<String> = right.pre.split('.');
    for (i in 0...Std.int(Math.max(leftParts.length, rightParts.length)))
    {
      if (i >= leftParts.length) return -1;
      if (i >= rightParts.length) return 1;
      final x:Null<Int> = Std.parseInt(leftParts[i]);
      final y:Null<Int> = Std.parseInt(rightParts[i]);
      if (x != null && y != null && x != y) return x > y ? 1 : -1;
      if (x == null || y == null)
      {
        if (leftParts[i] != rightParts[i]) return leftParts[i] > rightParts[i] ? 1 : -1;
      }
    }
    return 0;
  }

  static function split(version:String):{numbers:Array<Int>, pre:String}
  {
    var main:String = version;
    final plus:Int = main.indexOf('+');
    if (plus >= 0) main = main.substr(0, plus);
    var pre:String = '';
    final dash:Int = main.indexOf('-');
    if (dash >= 0)
    {
      pre = main.substr(dash + 1);
      main = main.substr(0, dash);
    }
    return {numbers: [for (part in main.split('.')) Std.parseInt(part) ?? 0], pre: pre};
  }

  public static function clearCache():Void
  {
    cache = [];
    saveCache();
  }

  static function fetch(modId:String, current:String, url:String):ModUpdateInfo
  {
    final github = ~/^https?:\/\/github\.com\/([^\/]+)\/([^\/#?]+)/i;
    if (github.match(url))
    {
      final repo:String = github.matched(1) + '/' + StringTools.replace(github.matched(2), '.git', '');
      final body = request('https://api.github.com/repos/$repo/releases/latest');
      if (body.error != null) return result(modId, current, current, url, null, '', body.error);
      try
      {
        final data:Dynamic = Json.parse(body.text);
        final tag:String = Std.string(data.tag_name ?? '');
        var download:Null<String> = null;
        final assets:Array<Dynamic> = data.assets ?? [];
        for (asset in assets)
        {
          final name:String = Std.string(asset.name ?? '').toLowerCase();
          if (StringTools.endsWith(name, '.zip') || StringTools.endsWith(name, '.fnfmod') || StringTools.endsWith(name, '.polymod'))
          {
            download = asset.browser_download_url;
            break;
          }
        }
        if (download == null) download = data.zipball_url;
        return result(modId, current, clean(tag), Std.string(data.html_url ?? url), download, Std.string(data.body ?? ''), null);
      }
      catch (e:Dynamic)
      {
        return result(modId, current, current, url, null, '', 'Bad GitHub answer: $e');
      }
    }
    final body = request(url);
    if (body.error != null) return result(modId, current, current, url, null, '', body.error);
    try
    {
      final data:Dynamic = Json.parse(body.text);
      final latest:String = Std.string(data.version ?? data.mod_version ?? '');
      if (latest.length == 0) return result(modId, current, current, url, null, '', 'The update file has no version');
      return result(modId, current, clean(latest), Std.string(data.url ?? data.homepage ?? url), data.download, Std.string(data.notes ?? data.changelog ?? ''), null);
    }
    catch (e:Dynamic)
    {
      return result(modId, current, current, url, null, '', 'Bad update file: $e');
    }
  }

  static function result(modId:String, current:String, latest:String, page:String, download:Null<String>, notes:String, error:Null<String>):ModUpdateInfo
  {
    return {
      modId: modId,
      current: current,
      latest: latest,
      available: error == null && isNewer(latest, current),
      page: page,
      download: download,
      notes: notes,
      error: error
    };
  }

  static function request(url:String):{text:String, error:Null<String>}
  {
    #if sys
    var text:String = '';
    var error:Null<String> = null;
    var redirects:Int = 0;
    var target:String = url;
    while (true)
    {
      final http = new haxe.Http(target);
      http.setHeader('User-Agent', userAgent);
      http.setHeader('Accept', 'application/json');
      #if (haxe >= version("4.3.0"))
      http.cnxTimeout = timeoutSeconds;
      #end
      var status:Int = 0;
      var location:Null<String> = null;
      http.onStatus = code ->
      {
        status = code;
        for (key => value in http.responseHeaders)
          if (key.toLowerCase() == 'location') location = value;
      };
      http.onData = data -> text = data;
      http.onError = message -> error = message;
      error = null;
      try
      {
        http.request(false);
      }
      catch (e:Dynamic)
      {
        error = Std.string(e);
      }
      if (status >= 300 && status < 400 && location != null && redirects < 5)
      {
        redirects++;
        target = location;
        continue;
      }
      if (error == null && status >= 400) error = 'HTTP $status';
      return {text: text, error: error};
    }
    #else
    return {text: '', error: 'Update checks need a sys target'};
    #end
  }

  static function clean(version:String):String
  {
    var value:String = StringTools.trim(version);
    if (value.length > 1 && (value.charAt(0) == 'v' || value.charAt(0) == 'V')) value = value.substr(1);
    return value;
  }

  static function loadCache():Map<String, {time:Float, info:ModUpdateInfo}>
  {
    if (cache != null) return cache;
    final loaded:Map<String, {time:Float, info:ModUpdateInfo}> = [];
    #if sys
    try
    {
      if (sys.FileSystem.exists(cacheFile))
      {
        final data:Dynamic = Json.parse(sys.io.File.getContent(cacheFile));
        for (id in Reflect.fields(data))
          loaded.set(id, Reflect.field(data, id));
      }
    }
    catch (_:Dynamic) {}
    #end
    cache = loaded;
    return loaded;
  }

  static function saveCache():Void
  {
    #if sys
    final data:Dynamic = {};
    for (id => entry in loadCache())
      Reflect.setField(data, id, entry);
    try
    {
      final folder:String = haxe.io.Path.directory(cacheFile);
      if (folder.length > 0 && !sys.FileSystem.exists(folder)) sys.FileSystem.createDirectory(folder);
      sys.io.File.saveContent(cacheFile, Json.stringify(data));
    }
    catch (_:Dynamic) {}
    #end
  }
}
