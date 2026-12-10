package polymod.mods;

#if (sys && lime)
import haxe.Json;
import haxe.io.Bytes;
import haxe.io.Path;
import lime.graphics.Image;
import lime.graphics.ImageBuffer;
import lime.utils.UInt8Array;
import sys.FileSystem;
import sys.io.File;

typedef ModTextureEntry =
{
  var width:Int;
  var height:Int;
  var storedWidth:Int;
  var storedHeight:Int;
}

typedef ModTextureReport =
{
  var checked:Int;
  var shrunk:Array<String>;
  var failed:Array<String>;
  var savedBytes:Float;
}

class ModTextures
{
  public static inline var MANIFEST:String = '_polymod_textures.json';
  public static inline var ORIGINALS:String = '_polymod_originals';
  public static inline var VERSION:Int = 1;

  public static var keepOriginals:Bool = true;

  public static var maxDecodePixels:Int = 48 * 1024 * 1024;

  #if target.threaded
  static final jobMutex:sys.thread.Mutex = new sys.thread.Mutex();
  static final running:Map<String, Bool> = [];
  static final finished:Array<{dir:String, report:ModTextureReport, onDone:Null<ModTextureReport->Void>}> = [];
  #end
  public static var extensions:Array<String> = ['png', 'jpg', 'jpeg'];

  static final registered:Map<String, Map<String, ModTextureEntry>> = [];
  static var lookup:Map<String, ModTextureEntry> = [];

  public static function readManifest(dir:String):Map<String, ModTextureEntry>
  {
    var result:Map<String, ModTextureEntry> = [];
    var path:String = Path.join([dir, MANIFEST]);
    if (!FileSystem.exists(path)) return result;
    try
    {
      var data:Dynamic = Json.parse(File.getContent(path));
      var entries:Dynamic = data.entries;
      if (entries == null) return result;
      for (key in Reflect.fields(entries))
      {
        var value:Dynamic = Reflect.field(entries, key);
        if (value == null) continue;
        result.set(key, {
          width: Std.int(value.width),
          height: Std.int(value.height),
          storedWidth: Std.int(value.storedWidth),
          storedHeight: Std.int(value.storedHeight)
        });
      }
    }
    catch (_:Dynamic) {}
    return result;
  }

  static function writeManifest(dir:String, entries:Map<String, ModTextureEntry>, maxSize:Int):Void
  {
    var path:String = Path.join([dir, MANIFEST]);
    var data:Dynamic = {};
    for (key => entry in entries)
      Reflect.setField(data, key, entry);
    try
    {
      File.saveContent(path, Json.stringify({
        version: VERSION,
        maxSize: maxSize,
        signature: signature(dir),
        entries: data
      }, null, '  '));
    }
    catch (_:Dynamic) {}
  }

  public static function signature(dir:String):String
  {
    var parts:Array<String> = [];
    for (relative in imageFiles(dir))
    {
      try
      {
        var stat = FileSystem.stat(Path.join([dir, relative]));
        parts.push('$relative:${stat.size}:${stat.mtime.getTime()}');
      }
      catch (_:Dynamic)
      {
        parts.push(relative);
      }
    }
    return haxe.crypto.Md5.encode(parts.join('|'));
  }

  public static function isUpToDate(dir:String, maxSize:Int):Bool
  {
    var path:String = Path.join([dir, MANIFEST]);
    if (!FileSystem.exists(path)) return false;
    try
    {
      var data:Dynamic = Json.parse(File.getContent(path));
      return data.version == VERSION && data.maxSize == maxSize && data.signature == signature(dir);
    }
    catch (_:Dynamic)
    {
      return false;
    }
  }

  public static function needsWork(dir:String, maxSize:Int):Bool
  {
    if (maxSize <= 0) return false;
    var manifest:Map<String, ModTextureEntry> = readManifest(dir);
    for (relative in imageFiles(dir))
    {
      var info = ModAssets.imageSize(Path.join([dir, relative]));
      if (info == null) continue;
      if (info.width > maxSize || info.height > maxSize) return true;
      var entry:Null<ModTextureEntry> = manifest.get(relative);
      if (entry != null && (entry.storedWidth != info.width || entry.storedHeight != info.height)) return true;
    }
    return false;
  }

  public static function optimize(dir:String, maxSize:Int, ?onProgress:(Int, Int, String) -> Void, registerAfter:Bool = true):ModTextureReport
  {
    var report:ModTextureReport = {
      checked: 0,
      shrunk: [],
      failed: [],
      savedBytes: 0
    };
    if (maxSize <= 0 || !FileSystem.exists(dir)) return report;

    var manifest:Map<String, ModTextureEntry> = readManifest(dir);
    var files:Array<String> = imageFiles(dir);
    var oversized:Array<{relative:String, width:Int, height:Int}> = [];

    for (relative in files)
    {
      report.checked++;
      var info = ModAssets.imageSize(Path.join([dir, relative]));
      if (info == null) continue;
      var entry:Null<ModTextureEntry> = manifest.get(relative);
      if (entry != null && (entry.storedWidth != info.width || entry.storedHeight != info.height))
      {
        manifest.remove(relative);
        entry = null;
      }
      if (info.width > maxSize || info.height > maxSize) oversized.push({relative: relative, width: info.width, height: info.height});
    }

    for (known in [for (key in manifest.keys()) key])
      if (!files.contains(known)) manifest.remove(known);

    var index:Int = 0;
    for (item in oversized)
    {
      if (onProgress != null) onProgress(index, oversized.length, item.relative);
      index++;
      var path:String = Path.join([dir, item.relative]);
      if ((item.width : Float) * item.height > maxDecodePixels)
      {
        report.failed.push(item.relative);
        continue;
      }
      #if cpp
      cpp.vm.Gc.run(true);
      #end
      try
      {
        var image:Null<Image> = Image.fromFile(path);
        if (image == null || image.buffer == null || image.buffer.data == null)
        {
          report.failed.push(item.relative);
          continue;
        }
        var previous:Null<ModTextureEntry> = manifest.get(item.relative);
        var sourceWidth:Int = previous != null ? previous.width : image.width;
        var sourceHeight:Int = previous != null ? previous.height : image.height;
        var factor:Int = 1;
        while (Math.ceil(image.width / factor) > maxSize || Math.ceil(image.height / factor) > maxSize)
          factor *= 2;
        var current:Null<Image> = factor > 1 ? downscale(image, factor) : null;
        image.buffer.data = null;
        image = null;
        if (current == null)
        {
          report.failed.push(item.relative);
          continue;
        }
        var encoded:Null<Bytes> = current.encode(Path.extension(path).toLowerCase() == 'png' ? lime.graphics.ImageFileFormat.PNG : lime.graphics.ImageFileFormat.JPEG, 90);
        var width:Int = current.width;
        var height:Int = current.height;
        current.buffer.data = null;
        if (encoded == null || encoded.length == 0)
        {
          report.failed.push(item.relative);
          continue;
        }
        if (keepOriginals && previous == null)
        {
          var backup:String = Path.join([dir, ORIGINALS, item.relative]);
          createDirectory(Path.directory(backup));
          if (!FileSystem.exists(backup)) File.copy(path, backup);
        }
        var temp:String = path + '.tmp';
        File.saveBytes(temp, encoded);
        replaceFile(temp, path);
        manifest.set(item.relative, {
          width: sourceWidth,
          height: sourceHeight,
          storedWidth: width,
          storedHeight: height
        });
        report.shrunk.push(item.relative);
        report.savedBytes += (item.width * item.height - width * height) * 4.0;
      }
      catch (_:Dynamic)
      {
        report.failed.push(item.relative);
      }
      #if cpp
      cpp.vm.Gc.run(true);
      #end
    }

    writeManifest(dir, manifest, maxSize);
    if (registerAfter && registered.exists(normalize(dir))) register(dir);
    return report;
  }

  public static function restore(dir:String):Int
  {
    var originals:String = Path.join([dir, ORIGINALS]);
    var restored:Int = 0;
    var manifest:Map<String, ModTextureEntry> = readManifest(dir);
    for (relative in [for (key in manifest.keys()) key])
    {
      var backup:String = Path.join([originals, relative]);
      if (!FileSystem.exists(backup)) continue;
      File.copy(backup, Path.join([dir, relative]));
      FileSystem.deleteFile(backup);
      manifest.remove(relative);
      restored++;
    }
    writeManifest(dir, manifest, -1);
    if (registered.exists(normalize(dir))) register(dir);
    return restored;
  }

  public static function register(dir:String):Void
  {
    registered.set(normalize(dir), readManifest(dir));
    rebuild();
  }

  public static function unregister(dir:String):Void
  {
    registered.remove(normalize(dir));
    rebuild();
  }

  public static function clear():Void
  {
    registered.clear();
    rebuild();
  }

  static function rebuild():Void
  {
    lookup = [];
    for (entries in registered)
      for (relative => entry in entries)
        lookup.set(relative.toLowerCase(), entry);
  }

  public static function sourceSize(id:String, width:Int, height:Int):Null<{width:Int, height:Int}>
  {
    if (id == null || !lookup.keys().hasNext()) return null;
    var path:String = id;
    var colon:Int = path.indexOf(':');
    if (colon >= 0 && colon < 16) path = path.substr(colon + 1);
    var owner:Null<{dir:String, relative:String}> = ownerOf(path);
    if (owner != null)
    {
      var entries:Null<Map<String, ModTextureEntry>> = registered.get(owner.dir);
      if (entries == null) return null;
      var wanted:String = owner.relative.toLowerCase();
      for (relative => entry in entries)
      {
        if (relative.toLowerCase() != wanted) continue;
        return entry.storedWidth == width && entry.storedHeight == height ? {width: entry.width, height: entry.height} : null;
      }
      return null;
    }
    if (resolvesFromMods()) return null;
    path = normalize(path).toLowerCase();
    while (path.length > 0)
    {
      var entry:Null<ModTextureEntry> = lookup.get(path);
      if (entry != null)
        return entry.storedWidth == width && entry.storedHeight == height ? {width: entry.width, height: entry.height} : null;
      var slash:Int = path.indexOf('/');
      if (slash < 0) break;
      path = path.substr(slash + 1);
    }
    return null;
  }

  static function resolvesFromMods():Bool
  {
    @:privateAccess
    return polymod.Polymod.assetLibrary != null;
  }

  static function ownerOf(path:String):Null<{dir:String, relative:String}>
  {
    @:privateAccess
    var library = polymod.Polymod.assetLibrary;
    if (library == null) return null;
    var file:String = normalize(library.file(path));
    if (file.length == 0) return null;
    var best:Null<String> = null;
    for (dir in registered.keys())
      if (StringTools.startsWith(file, dir + '/') && (best == null || dir.length > best.length)) best = dir;
    if (best == null)
    {
      var absolute:String = normalize(FileSystem.absolutePath(file));
      for (dir in registered.keys())
      {
        var full:String = normalize(FileSystem.absolutePath(dir));
        if (StringTools.startsWith(absolute, full + '/') && (best == null || dir.length > best.length))
        {
          best = dir;
          file = dir + absolute.substr(full.length);
        }
      }
    }
    if (best == null) return null;
    return {dir: best, relative: file.substr(best.length + 1)};
  }

  static function replaceFile(temp:String, path:String):Void
  {
    #if windows
    FileSystem.deleteFile(path);
    #end
    try
    {
      FileSystem.rename(temp, path);
    }
    catch (_:Dynamic)
    {
      if (FileSystem.exists(path)) FileSystem.deleteFile(path);
      FileSystem.rename(temp, path);
    }
  }

  public static function downscale(image:Image, factor:Int):Null<Image>
  {
    if (factor <= 1) return null;
    if (factor == 2) return halve(image);
    var width:Int = image.width;
    var height:Int = image.height;
    var outWidth:Int = Std.int(Math.max(1, Math.ceil(width / factor)));
    var outHeight:Int = Std.int(Math.max(1, Math.ceil(height / factor)));
    if (image.premultiplied) image.premultiplied = false;
    if (image.format != RGBA32) image.format = RGBA32;
    var source:UInt8Array = image.buffer.data;
    var out:UInt8Array = new UInt8Array(outWidth * outHeight * 4);
    var stride:Int = width * 4;
    for (y in 0...outHeight)
    {
      var startY:Int = y * factor;
      var endY:Int = startY + factor < height ? startY + factor : height;
      for (x in 0...outWidth)
      {
        var startX:Int = x * factor;
        var endX:Int = startX + factor < width ? startX + factor : width;
        var red:Float = 0;
        var green:Float = 0;
        var blue:Float = 0;
        var plainRed:Float = 0;
        var plainGreen:Float = 0;
        var plainBlue:Float = 0;
        var alpha:Int = 0;
        var count:Int = 0;
        for (sy in startY...endY)
        {
          var row:Int = sy * stride;
          for (sx in startX...endX)
          {
            var i:Int = row + sx * 4;
            var a:Int = source[i + 3];
            red += source[i] * a;
            green += source[i + 1] * a;
            blue += source[i + 2] * a;
            plainRed += source[i];
            plainGreen += source[i + 1];
            plainBlue += source[i + 2];
            alpha += a;
            count++;
          }
        }
        var o:Int = (y * outWidth + x) * 4;
        if (alpha == 0)
        {
          out[o] = Std.int(plainRed / count);
          out[o + 1] = Std.int(plainGreen / count);
          out[o + 2] = Std.int(plainBlue / count);
          out[o + 3] = 0;
          continue;
        }
        out[o] = Std.int(red / alpha + 0.5);
        out[o + 1] = Std.int(green / alpha + 0.5);
        out[o + 2] = Std.int(blue / alpha + 0.5);
        out[o + 3] = Std.int(alpha / count + 0.5);
      }
    }
    var buffer:ImageBuffer = new ImageBuffer(out, outWidth, outHeight, 32, RGBA32);
    buffer.transparent = image.buffer.transparent;
    return new Image(buffer);
  }

  public static function isOptimizing(dir:String):Bool
  {
    #if target.threaded
    jobMutex.acquire();
    var result:Bool = running.exists(normalize(dir));
    jobMutex.release();
    return result;
    #else
    return false;
    #end
  }

  public static function optimizeInBackground(dir:String, maxSize:Int, ?onDone:ModTextureReport->Void):Bool
  {
    #if target.threaded
    var key:String = normalize(dir);
    jobMutex.acquire();
    if (running.exists(key))
    {
      jobMutex.release();
      return false;
    }
    running.set(key, true);
    jobMutex.release();
    sys.thread.Thread.create(() ->
    {
      var report:ModTextureReport = {checked: 0, shrunk: [], failed: [], savedBytes: 0};
      try
      {
        report = optimize(dir, maxSize, null, false);
      }
      catch (_:Dynamic) {}
      jobMutex.acquire();
      running.remove(key);
      finished.push({dir: dir, report: report, onDone: onDone});
      jobMutex.release();
    });
    return true;
    #else
    var report:ModTextureReport = optimize(dir, maxSize);
    if (onDone != null) onDone(report);
    return true;
    #end
  }

  public static function update():Int
  {
    #if target.threaded
    if (finished.length == 0) return 0;
    jobMutex.acquire();
    var done = finished.splice(0, finished.length);
    jobMutex.release();
    for (job in done)
    {
      if (registered.exists(normalize(job.dir))) register(job.dir);
      if (job.onDone != null) job.onDone(job.report);
    }
    return done.length;
    #else
    return 0;
    #end
  }

  public static function halve(image:Image):Null<Image>
  {
    var width:Int = image.width;
    var height:Int = image.height;
    if (width < 2 && height < 2) return null;
    var outWidth:Int = Std.int(Math.max(1, Math.ceil(width / 2)));
    var outHeight:Int = Std.int(Math.max(1, Math.ceil(height / 2)));
    if (image.premultiplied) image.premultiplied = false;
    if (image.format != RGBA32) image.format = RGBA32;
    var source:UInt8Array = image.buffer.data;
    var out:UInt8Array = new UInt8Array(outWidth * outHeight * 4);
    var stride:Int = width * 4;
    for (y in 0...outHeight)
    {
      var y0:Int = y * 2;
      var y1:Int = y0 + 1 < height ? y0 + 1 : y0;
      for (x in 0...outWidth)
      {
        var x0:Int = x * 2;
        var x1:Int = x0 + 1 < width ? x0 + 1 : x0;
        var a:Int = y0 * stride + x0 * 4;
        var b:Int = y0 * stride + x1 * 4;
        var c:Int = y1 * stride + x0 * 4;
        var d:Int = y1 * stride + x1 * 4;
        var aa:Int = source[a + 3];
        var ba:Int = source[b + 3];
        var ca:Int = source[c + 3];
        var da:Int = source[d + 3];
        var alpha:Int = aa + ba + ca + da;
        var o:Int = (y * outWidth + x) * 4;
        if (alpha == 0)
        {
          out[o] = (source[a] + source[b] + source[c] + source[d]) >> 2;
          out[o + 1] = (source[a + 1] + source[b + 1] + source[c + 1] + source[d + 1]) >> 2;
          out[o + 2] = (source[a + 2] + source[b + 2] + source[c + 2] + source[d + 2]) >> 2;
          out[o + 3] = 0;
          continue;
        }
        var half:Int = alpha >> 1;
        out[o] = Std.int((source[a] * aa + source[b] * ba + source[c] * ca + source[d] * da + half) / alpha);
        out[o + 1] = Std.int((source[a + 1] * aa + source[b + 1] * ba + source[c + 1] * ca + source[d + 1] * da + half) / alpha);
        out[o + 2] = Std.int((source[a + 2] * aa + source[b + 2] * ba + source[c + 2] * ca + source[d + 2] * da + half) / alpha);
        out[o + 3] = (alpha + 2) >> 2;
      }
    }
    var buffer:ImageBuffer = new ImageBuffer(out, outWidth, outHeight, 32, RGBA32);
    buffer.transparent = image.buffer.transparent;
    return new Image(buffer);
  }

  public static function imageFiles(dir:String):Array<String>
  {
    var result:Array<String> = [];
    collect(dir, '', result, 0);
    return result;
  }

  static function collect(root:String, prefix:String, result:Array<String>, depth:Int):Void
  {
    if (depth > 32) return;
    var dir:String = prefix.length > 0 ? Path.join([root, prefix]) : root;
    if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) return;
    var entries:Array<String> = try FileSystem.readDirectory(dir) catch (_:Dynamic) [];
    for (entry in entries)
    {
      if (ModLayout.isJunk(entry) || entry == ORIGINALS) continue;
      var relative:String = prefix.length > 0 ? '$prefix/$entry' : entry;
      var full:String = Path.join([root, relative]);
      if (FileSystem.isDirectory(full)) collect(root, relative, result, depth + 1);
      else if (extensions.contains(Path.extension(entry).toLowerCase())) result.push(relative);
    }
  }

  static function createDirectory(path:String):Void
  {
    if (path.length > 0 && !FileSystem.exists(path)) FileSystem.createDirectory(path);
  }

  static function normalize(path:String):String
  {
    var result:String = StringTools.replace(path, '\\', '/');
    while (StringTools.startsWith(result, './'))
      result = result.substr(2);
    return Path.removeTrailingSlashes(result);
  }
}
#end
