package polymod.mods;

import haxe.io.Bytes;
import polymod.fs.PolymodFileSystem.IFileSystem;

using StringTools;

@:nullSafety
class ModLayerSource
{
  public final dir:String;

  public final root:String;

  public final fileSystem:IFileSystem;

  var listed:Null<Array<String>> = null;

  public function new(fileSystem:IFileSystem, dir:String, root:String)
  {
    this.fileSystem = fileSystem;
    this.dir = dir;
    this.root = root;
  }

  public function files():Array<String>
  {
    var list:Null<Array<String>> = listed;
    if (list == null)
    {
      list = [];
      if (fileSystem.isDirectory(root)) collect('', list);
      listed = list;
    }
    return list;
  }

  function collect(relative:String, output:Array<String>):Void
  {
    for (name in list(relative))
    {
      final child:String = relative.length == 0 ? name : '$relative/$name';
      if (isFolder(child)) collect(child, output);
      else
        output.push(child);
    }
  }

  public function list(relative:String = ''):Array<String>
  {
    final path:String = full(relative);
    return fileSystem.isDirectory(path) ? (fileSystem.readDirectory(path) ?? []) : [];
  }

  public function exists(relative:String):Bool
  {
    return fileSystem.exists(full(relative));
  }

  public function isFolder(relative:String):Bool
  {
    return fileSystem.isDirectory(full(relative));
  }

  public function read(relative:String):Null<Bytes>
  {
    return exists(relative) ? fileSystem.getFileBytes(full(relative)) : null;
  }

  public function text(relative:String):Null<String>
  {
    final bytes:Null<Bytes> = read(relative);
    if (bytes == null) return null;
    final content:String = bytes.toString();
    return content.charCodeAt(0) == 0xFEFF ? content.substr(1) : content;
  }

  public inline function full(relative:String):String
  {
    return relative.length == 0 ? root : '$root/$relative';
  }
}
