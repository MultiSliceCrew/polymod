package polymod.util;

import haxe.io.Bytes;

typedef ImageHeader =
{
  var format:String;

  var width:Int;

  var height:Int;
}

@:nullSafety
class ImageInfo
{
  public static function read(bytes:Null<Bytes>):Null<ImageHeader>
  {
    if (bytes == null || bytes.length < 12) return null;
    final first:Int = bytes.get(0);
    if (first == 0x89 && word(bytes, 1) == 0x504E47) return png(bytes);
    if (first == 0xFF && bytes.get(1) == 0xD8) return jpg(bytes);
    if (text(bytes, 0, 3) == 'GIF') return gif(bytes);
    if (text(bytes, 0, 2) == 'BM') return bytes.length < 26 ? null : sized('bmp', absolute(bytes.getInt32(18)), absolute(bytes.getInt32(22)));
    if (text(bytes, 0, 4) == 'RIFF' && text(bytes, 8, 4) == 'WEBP') return {format: 'webp', width: 0, height: 0};
    if (text(bytes, 0, 4) == 'qoif') return sized('qoi', big(bytes, 4), big(bytes, 8));
    if (first == 0x13 && bytes.get(1) == 0xAB && bytes.get(2) == 0xA1 && bytes.get(3) == 0x5C) return {format: 'astc', width: 0, height: 0};
    if (first == 0xAB && text(bytes, 1, 5) == 'KTX 1') return {format: 'ktx', width: 0, height: 0};
    if (first == 0xAB && text(bytes, 1, 5) == 'KTX 2') return {format: 'ktx2', width: 0, height: 0};
    if (text(bytes, 0, 4) == 'DDS ') return bytes.length < 20 ? null : sized('dds', bytes.getInt32(16), bytes.getInt32(12));
    return null;
  }

  public static function isImage(bytes:Null<Bytes>):Bool
  {
    return read(bytes) != null;
  }

  public static function problem(bytes:Null<Bytes>, maxSize:Int = 0):Null<String>
  {
    if (bytes == null || bytes.length == 0) return 'the file is empty';
    final header:Null<ImageHeader> = read(bytes);
    if (header == null) return 'the file is not a picture, or is damaged';
    if (maxSize > 0 && (header.width > maxSize || header.height > maxSize))
      return 'the picture is too big (${header.width}x${header.height}, the limit is ${maxSize}x$maxSize)';
    return null;
  }

  static function png(bytes:Bytes):Null<ImageHeader>
  {
    if (bytes.length < 33 || text(bytes, 12, 4) != 'IHDR') return null;
    if (!endsWithPngEnd(bytes)) return null;
    return sized('png', big(bytes, 16), big(bytes, 20));
  }

  static function endsWithPngEnd(bytes:Bytes):Bool
  {
    var i:Int = bytes.length - 8;
    final stop:Int = bytes.length > 65536 ? bytes.length - 65536 : 33;
    while (i >= stop)
    {
      if (bytes.get(i) == 'I'.code && text(bytes, i, 4) == 'IEND') return true;
      i--;
    }
    return false;
  }

  static function gif(bytes:Bytes):Null<ImageHeader>
  {
    if (bytes.length < 14 || (text(bytes, 3, 3) != '87a' && text(bytes, 3, 3) != '89a')) return null;
    var i:Int = 13;
    if (bytes.get(10) & 0x80 != 0) i += 3 * (2 << (bytes.get(10) & 7));
    while (i < bytes.length)
    {
      final block:Int = bytes.get(i);
      if (block == 0x2C) return i + 10 < bytes.length ? sized('gif', short(bytes, 6), short(bytes, 8)) : null;
      if (block != 0x21) return null;
      i += 2;
      while (i < bytes.length && bytes.get(i) != 0) i += bytes.get(i) + 1;
      i++;
    }
    return null;
  }

  static function jpg(bytes:Bytes):Null<ImageHeader>
  {
    var i:Int = 2;
    while (i + 9 < bytes.length)
    {
      if (bytes.get(i) != 0xFF)
      {
        i++;
        continue;
      }
      final marker:Int = bytes.get(i + 1);
      if (marker == 0xFF)
      {
        i++;
        continue;
      }
      if (marker == 0xD8 || marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7))
      {
        i += 2;
        continue;
      }
      if (marker == 0xD9 || marker == 0xDA) return null;
      if (marker >= 0xC0 && marker <= 0xCF && marker != 0xC4 && marker != 0xC8 && marker != 0xCC)
        return sized('jpg', bytes.get(i + 7) << 8 | bytes.get(i + 8), bytes.get(i + 5) << 8 | bytes.get(i + 6));
      final length:Int = bytes.get(i + 2) << 8 | bytes.get(i + 3);
      if (length < 2) return null;
      i += 2 + length;
    }
    return null;
  }

  static function sized(format:String, width:Int, height:Int):Null<ImageHeader>
  {
    return width <= 0 || height <= 0 ? null : {format: format, width: width, height: height};
  }

  static inline function absolute(value:Int):Int
  {
    return value < 0 ? -value : value;
  }

  static inline function short(bytes:Bytes, at:Int):Int
  {
    return bytes.get(at) | bytes.get(at + 1) << 8;
  }

  static inline function word(bytes:Bytes, at:Int):Int
  {
    return bytes.get(at) << 16 | bytes.get(at + 1) << 8 | bytes.get(at + 2);
  }

  static inline function big(bytes:Bytes, at:Int):Int
  {
    return bytes.get(at) << 24 | bytes.get(at + 1) << 16 | bytes.get(at + 2) << 8 | bytes.get(at + 3);
  }

  static function text(bytes:Bytes, at:Int, length:Int):String
  {
    if (at + length > bytes.length) return '';
    final result:StringBuf = new StringBuf();
    for (i in 0...length) result.addChar(bytes.get(at + i));
    return result.toString();
  }
}
