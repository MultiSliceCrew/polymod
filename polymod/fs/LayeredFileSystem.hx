package polymod.fs;

import haxe.io.Bytes;
import haxe.io.Path;
import polymod.fs.PolymodFileSystem.IFileSystem;
import polymod.mods.ModLayer;
import polymod.mods.ModLayerSource;
import polymod.mods.ModProject;
import polymod.util.ThreadSafety.SafeMap;

using StringTools;

typedef ModLayerMaker = ModLayerSource->Null<ModLayer>;

class LayeredFileSystem extends BaseFileSystem
{
  public final inner:IFileSystem;

  public final makers:Array<ModLayerMaker>;

  final layers:SafeMap<Array<ModLayer>> = new SafeMap<Array<ModLayer>>();

  final root:String;

  public function new(inner:IFileSystem, ?makers:Array<ModLayerMaker>)
  {
    super({modRoot: inner.modRoot});
    this.inner = inner;
    this.makers = makers ?? [ModProject.layerOf];
    root = clean(modRoot);
  }

  public function forgetLayers(?dir:String):Void
  {
    if (dir == null) layers.clear();
    else
      layers.remove(dir);
  }

  public function layersOf(dir:String):Array<ModLayer>
  {
    final known:Null<Array<ModLayer>> = layers.get(dir);
    if (known != null) return known;
    final result:Array<ModLayer> = [];
    if (isModDir(dir))
    {
      final source:ModLayerSource = new ModLayerSource(inner, dir, '$root/$dir');
      for (maker in makers)
      {
        var layer:Null<ModLayer> = null;
        try
        {
          layer = maker(source);
        }
        catch (e:Dynamic)
        {
          Polymod.warning(MOD_LOAD_FAILED, 'Could not read the folders of the mod $dir: $e');
        }
        if (layer != null && !layer.isEmpty()) result.push(layer);
      }
    }
    layers.set(dir, result);
    return result;
  }

  public function layerOf(dir:String, name:String):Null<ModLayer>
  {
    for (layer in layersOf(dir))
      if (layer.name == name) return layer;
    return null;
  }

  function isModDir(dir:String):Bool
  {
    return dir.length > 0 && !dir.startsWith('.') && !dir.startsWith('_');
  }

  static function clean(path:String):String
  {
    return Path.removeTrailingSlashes(Path.normalize(path.replace('\\', '/')));
  }

  function split(path:String):Null<{dir:String, relative:String}>
  {
    final full:String = clean(path);
    if (!full.startsWith('$root/')) return null;
    final rest:String = full.substr(root.length + 1);
    final slash:Int = rest.indexOf('/');
    final dir:String = slash < 0 ? rest : rest.substr(0, slash);
    return isModDir(dir) ? {dir: dir, relative: slash < 0 ? '' : rest.substr(slash + 1)} : null;
  }

  function find(path:String):Null<{layer:ModLayer, entry:ModLayerEntry, dir:String}>
  {
    final parts = split(path);
    if (parts == null || parts.relative.length == 0) return null;
    final list:Array<ModLayer> = layersOf(parts.dir);
    if (list.length == 0) return null;
    for (layer in list)
    {
      if (!layer.replaces) continue;
      final entry:Null<ModLayerEntry> = layer.resolve(parts.relative);
      if (entry != null) return {layer: layer, entry: entry, dir: parts.dir};
    }
    if (inner.exists(path)) return null;
    for (layer in list)
    {
      if (layer.replaces) continue;
      final entry:Null<ModLayerEntry> = layer.resolve(parts.relative);
      if (entry != null) return {layer: layer, entry: entry, dir: parts.dir};
    }
    return null;
  }

  function isHidden(path:String):Bool
  {
    final parts = split(path);
    if (parts == null || parts.relative.length == 0) return false;
    for (layer in layersOf(parts.dir))
      if (layer.isHidden(parts.relative)) return true;
    return false;
  }

  function isLayerFolder(path:String):Bool
  {
    final parts = split(path);
    if (parts == null) return false;
    for (layer in layersOf(parts.dir))
      if (layer.isFolder(parts.relative)) return true;
    return false;
  }

  function sourceOf(found:{layer:ModLayer, entry:ModLayerEntry, dir:String}):Null<String>
  {
    return found.entry.source == null ? null : '$root/${found.dir}/${found.entry.source}';
  }

  public function exists(path:String):Bool
  {
    if (path == null) return false;
    if (find(path) != null || isLayerFolder(path)) return true;
    return inner.exists(path) && !isHidden(path);
  }

  public function isDirectory(path:String):Bool
  {
    if (path == null) return false;
    if (isLayerFolder(path)) return true;
    return inner.isDirectory(path) && !isHidden(path);
  }

  public function readDirectory(path:String):Array<String>
  {
    final parts = split(path);
    if (parts == null) return inner.readDirectory(path);
    final list:Array<ModLayer> = layersOf(parts.dir);
    final hidden:Bool = isHidden(path);
    final result:Array<String> = hidden || !inner.isDirectory(path) ? [] : (inner.readDirectory(path) ?? []).copy();
    if (list.length == 0) return result;

    final seen:Map<String, Bool> = [];
    var i:Int = result.length;
    while (i-- > 0)
    {
      final child:String = parts.relative.length == 0 ? result[i] : '${parts.relative}/${result[i]}';
      var gone:Bool = false;
      for (layer in list)
        if (layer.isHidden(child) && !layer.isFolder(child) && !layer.has(child)) gone = true;
      if (gone) result.splice(i, 1);
      else
        seen.set(result[i].toLowerCase(), true);
    }
    for (layer in list)
    {
      for (name in layer.children(parts.relative))
      {
        if (seen.exists(name.toLowerCase())) continue;
        seen.set(name.toLowerCase(), true);
        result.push(name);
      }
    }
    return result;
  }

  public function readDirectoryRecursive(path:String):Array<String>
  {
    final result:Array<String> = [];
    if (isDirectory(path)) collect(clean(path), '', result);
    return result;
  }

  function collect(base:String, relative:String, output:Array<String>):Void
  {
    for (name in readDirectory(relative.length == 0 ? base : '$base/$relative'))
    {
      final child:String = relative.length == 0 ? name : '$relative/$name';
      if (isDirectory('$base/$child')) collect(base, child, output);
      else
        output.push(child);
    }
  }

  public function getFileBytes(path:String):Null<Bytes>
  {
    final found = find(path);
    if (found != null) return found.layer.bytes(found.entry, (source) -> inner.getFileBytes('$root/${found.dir}/$source'));
    return isHidden(path) ? null : inner.getFileBytes(path);
  }

  override public function getFileContent(path:String):Null<String>
  {
    final found = find(path);
    if (found != null)
    {
      final source:Null<String> = sourceOf(found);
      return source != null ? inner.getFileContent(source) : getFileBytes(path)?.toString();
    }
    return isHidden(path) ? null : inner.getFileContent(path);
  }

  override public function diskPath(path:String):Null<String>
  {
    final found = find(path);
    if (found == null) return inner.diskPath(path);
    final source:Null<String> = sourceOf(found);
    return source == null ? null : inner.diskPath(source);
  }

  public function assetPathOf(dir:String, source:String):String
  {
    for (layer in layersOf(dir))
    {
      final path:Null<String> = layer.pathOf(source);
      if (path != null) return path;
    }
    return layerOf(dir, ModProject.LAYER) == null ? source : ModProject.pathOf(source) ?? source;
  }

  override public function onLoadMod(modId:String):Void
  {
    final dir:String = modMetadataLocations.get(modId) ?? modId;
    forgetLayers(dir);
    if (hasOwnMetadata(modId, dir)) inner.onLoadMod(modId);
  }

  override public function onUnloadMod(modId:String):Void
  {
    if (hasOwnMetadata(modId, modMetadataLocations.get(modId) ?? modId)) inner.onUnloadMod(modId);
  }

  function hasOwnMetadata(modId:String, dir:String):Bool
  {
    if (!inner.exists('$root/$dir/${PolymodConfig.modMetadataFile}')) return false;
    final base:Null<BaseFileSystem> = Std.downcast(cast inner, BaseFileSystem);
    if (base != null) base.modMetadataLocations.set(modId, dir);
    return true;
  }
}
