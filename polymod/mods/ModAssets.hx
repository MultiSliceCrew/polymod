package polymod.mods;

#if sys
import haxe.io.Bytes;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

typedef ModImageInfo =
{
  var path:String;
  var format:String;
  var width:Int;
  var height:Int;
  var bytes:Float;
}

typedef ModAssetSummary =
{
  var images:Int;
  var textureBytes:Float;
  var largest:Null<ModImageInfo>;
  var oversized:Array<ModImageInfo>;
  var audioFiles:Int;
  var audioBytes:Float;
  var scripts:Int;
  var files:Int;
  var diskBytes:Float;
}

class ModAssets
{
  public static var imageExtensions:Array<String> = ['png', 'jpg', 'jpeg', 'bmp', 'tga', 'qoi', 'gif'];
  public static var audioExtensions:Array<String> = ['ogg', 'mp3', 'wav', 'flac'];
  public static var scriptExtensions:Array<String> = ['hx', 'hxc', 'hxs', 'hscript', 'lua', 'py', 'ms', 'mss'];

  public static function imageSize(path:String):Null<ModImageInfo>
  {
    var header:Null<Bytes> = readHeader(path, 64 * 1024);
    if (header == null) return null;
    var size:Null<{format:String, width:Int, height:Int}> = parseHeader(header);
    if (size == null) return null;
    return {
      path: path,
      format: size.format,
      width: size.width,
      height: size.height,
      bytes: size.width * size.height * 4.0
    };
  }

  public static function parseHeader(bytes:Bytes):Null<{format:String, width:Int, height:Int}>
  {
    if (bytes == null || bytes.length < 10) return null;

    if (bytes.length >= 24 && bytes.get(0) == 0x89 && bytes.get(1) == 0x50 && bytes.get(2) == 0x4E && bytes.get(3) == 0x47)
      return {format: 'png', width: readBE32(bytes, 16), height: readBE32(bytes, 20)};

    if (bytes.get(0) == 0x71 && bytes.get(1) == 0x6F && bytes.get(2) == 0x69 && bytes.get(3) == 0x66 && bytes.length >= 12)
      return {format: 'qoi', width: readBE32(bytes, 4), height: readBE32(bytes, 8)};

    if (bytes.get(0) == 0x42 && bytes.get(1) == 0x4D && bytes.length >= 26)
      return {format: 'bmp', width: readLE32(bytes, 18), height: Std.int(Math.abs(readLE32(bytes, 22)))};

    if (bytes.get(0) == 0x47 && bytes.get(1) == 0x49 && bytes.get(2) == 0x46)
      return {format: 'gif', width: bytes.get(6) | (bytes.get(7) << 8), height: bytes.get(8) | (bytes.get(9) << 8)};

    if (bytes.get(0) == 0xFF && bytes.get(1) == 0xD8) return parseJpeg(bytes);

    if (bytes.length >= 18 && (bytes.get(2) == 2 || bytes.get(2) == 3 || bytes.get(2) == 10 || bytes.get(2) == 11))
    {
      var width:Int = bytes.get(12) | (bytes.get(13) << 8);
      var height:Int = bytes.get(14) | (bytes.get(15) << 8);
      var depth:Int = bytes.get(16);
      if (width > 0 && height > 0 && (depth == 8 || depth == 16 || depth == 24 || depth == 32)) return {format: 'tga', width: width, height: height};
    }

    return null;
  }

  public static function scan(dir:String, ?maxTextureSize:Int):ModAssetSummary
  {
    var summary:ModAssetSummary = {
      images: 0,
      textureBytes: 0,
      largest: null,
      oversized: [],
      audioFiles: 0,
      audioBytes: 0,
      scripts: 0,
      files: 0,
      diskBytes: 0
    };
    walk(dir, summary, maxTextureSize == null ? 0 : maxTextureSize, 0);
    summary.oversized.sort((a, b) -> b.bytes > a.bytes ? 1 : (b.bytes < a.bytes ? -1 : 0));
    return summary;
  }

  public static function images(dir:String):Array<ModImageInfo>
  {
    var result:Array<ModImageInfo> = [];
    collectImages(dir, result, 0);
    result.sort((a, b) -> b.bytes > a.bytes ? 1 : (b.bytes < a.bytes ? -1 : 0));
    return result;
  }

  public static function heaviest(dir:String, count:Int = 5):Array<ModImageInfo>
  {
    return images(dir).slice(0, count);
  }

  public static function describe(summary:ModAssetSummary):String
  {
    var lines:Array<String> = [
      'Files: ${summary.files} (${formatBytes(summary.diskBytes)})',
      'Images: ${summary.images}, texture memory: ${formatBytes(summary.textureBytes)}',
      'Audio: ${summary.audioFiles} (${formatBytes(summary.audioBytes)})',
      'Scripts: ${summary.scripts}'
    ];
    if (summary.largest != null)
      lines.push('Largest image: ${Path.withoutDirectory(summary.largest.path)} ${summary.largest.width}x${summary.largest.height}');
    if (summary.oversized.length > 0) lines.push('Images over the texture limit: ${summary.oversized.length}');
    return lines.join('\n');
  }

  public static function formatBytes(bytes:Float):String
  {
    var units:Array<String> = ['B', 'KB', 'MB', 'GB'];
    var unit:Int = 0;
    while (bytes >= 1024 && unit < units.length - 1)
    {
      bytes /= 1024;
      unit++;
    }
    return '${Math.round(bytes * 10) / 10} ${units[unit]}';
  }

  static function walk(dir:String, summary:ModAssetSummary, maxTextureSize:Int, depth:Int):Void
  {
    if (depth > 32 || !FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) return;
    for (entry in safeRead(dir))
    {
      if (ModLayout.isJunk(entry) || entry == '_polymod_originals') continue;
      var path:String = Path.join([dir, entry]);
      if (FileSystem.isDirectory(path))
      {
        walk(path, summary, maxTextureSize, depth + 1);
        continue;
      }

      var extension:String = Path.extension(entry).toLowerCase();
      var size:Float = fileSize(path);
      summary.files++;
      summary.diskBytes += size;

      if (imageExtensions.contains(extension))
      {
        var info:Null<ModImageInfo> = imageSize(path);
        if (info == null) continue;
        summary.images++;
        summary.textureBytes += info.bytes;
        if (summary.largest == null || info.bytes > summary.largest.bytes) summary.largest = info;
        if (maxTextureSize > 0 && (info.width > maxTextureSize || info.height > maxTextureSize)) summary.oversized.push(info);
      }
      else if (audioExtensions.contains(extension))
      {
        summary.audioFiles++;
        summary.audioBytes += size;
      }
      else if (scriptExtensions.contains(extension))
      {
        summary.scripts++;
      }
    }
  }

  static function collectImages(dir:String, result:Array<ModImageInfo>, depth:Int):Void
  {
    if (depth > 32 || !FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) return;
    for (entry in safeRead(dir))
    {
      if (ModLayout.isJunk(entry) || entry == '_polymod_originals') continue;
      var path:String = Path.join([dir, entry]);
      if (FileSystem.isDirectory(path)) collectImages(path, result, depth + 1);
      else if (imageExtensions.contains(Path.extension(entry).toLowerCase()))
      {
        var info:Null<ModImageInfo> = imageSize(path);
        if (info != null) result.push(info);
      }
    }
  }

  static function parseJpeg(bytes:Bytes):Null<{format:String, width:Int, height:Int}>
  {
    var offset:Int = 2;
    while (offset + 9 < bytes.length)
    {
      if (bytes.get(offset) != 0xFF)
      {
        offset++;
        continue;
      }
      var marker:Int = bytes.get(offset + 1);
      if (marker == 0xD8 || marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7))
      {
        offset += 2;
        continue;
      }
      var length:Int = (bytes.get(offset + 2) << 8) | bytes.get(offset + 3);
      if (marker >= 0xC0 && marker <= 0xCF && marker != 0xC4 && marker != 0xC8 && marker != 0xCC)
      {
        var height:Int = (bytes.get(offset + 5) << 8) | bytes.get(offset + 6);
        var width:Int = (bytes.get(offset + 7) << 8) | bytes.get(offset + 8);
        return {format: 'jpeg', width: width, height: height};
      }
      if (length < 2) return null;
      offset += 2 + length;
    }
    return null;
  }

  static function readHeader(path:String, length:Int):Null<Bytes>
  {
    try
    {
      var input = File.read(path, true);
      var buffer:Bytes = Bytes.alloc(length);
      var read:Int = 0;
      try
      {
        while (read < length)
        {
          var count:Int = input.readBytes(buffer, read, length - read);
          if (count <= 0) break;
          read += count;
        }
      }
      catch (e:haxe.io.Eof) {}
      input.close();
      return read == length ? buffer : buffer.sub(0, read);
    }
    catch (e:Dynamic)
    {
      return null;
    }
  }

  static function safeRead(dir:String):Array<String>
  {
    return try FileSystem.readDirectory(dir) catch (e:Dynamic) [];
  }

  static function fileSize(path:String):Float
  {
    return try FileSystem.stat(path).size catch (e:Dynamic) 0;
  }

  static inline function readBE32(bytes:Bytes, offset:Int):Int
  {
    return (bytes.get(offset) << 24) | (bytes.get(offset + 1) << 16) | (bytes.get(offset + 2) << 8) | bytes.get(offset + 3);
  }

  static inline function readLE32(bytes:Bytes, offset:Int):Int
  {
    return bytes.get(offset) | (bytes.get(offset + 1) << 8) | (bytes.get(offset + 2) << 16) | (bytes.get(offset + 3) << 24);
  }
}
#end
