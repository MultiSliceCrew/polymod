package polymod.mods;

import haxe.Json;
import haxe.io.Path;
import polymod.mods.ModManifest.ModManifestIssue;

using StringTools;

@:nullSafety(Off)
class ModProject
{
  public static inline final LAYER:String = 'project';

  public static var icons:Array<String> = ['icon.png', 'icon.jpg', 'icon.webp', 'icon.gif'];

  public static var workFolders:Array<String> = ['art', 'docs', 'source', 'tests'];

  static final PATCHES:Array<{name:String, folder:Void->String}> = [
    {name: 'merge', folder: () -> PolymodConfig.mergeFolder},
    {name: 'append', folder: () -> PolymodConfig.appendFolder},
    {name: 'replace', folder: () -> PolymodConfig.replaceFolder}
  ];

  public static function isProject(source:ModLayerSource):Bool
  {
    return source.exists(ModManifest.file) && !source.isFolder(ModManifest.file);
  }

  public static function manifestOf(source:ModLayerSource):Null<ModManifest>
  {
    return isProject(source) ? ModManifest.parse(source.text(ModManifest.file)) : null;
  }

  public static function layerOf(source:ModLayerSource):Null<ModLayer>
  {
    final manifest:Null<ModManifest> = manifestOf(source);
    if (manifest == null) return null;

    final layer:ModLayer = new ModLayer(LAYER, true);
    if (manifest.readable) report(manifest.text('id', source.dir), manifest.issues);

    if (manifest.readable) layer.makeText(PolymodConfig.modMetadataFile, () -> Json.stringify(manifest.toMetadata(source.dir), null, '  '));
    else
      layer.makeText(PolymodConfig.modMetadataFile, () -> source.text(ModManifest.file));
    for (file => text in manifest.sections())
      layer.makeText(file, () -> text);

    for (icon in icons)
    {
      if (!source.exists(icon)) continue;
      final extension:String = Path.extension(icon);
      final target:String = Lambda.find(PolymodConfig.modIconFile, name -> Path.extension(name) == extension) ?? PolymodConfig.modIconFile[0];
      layer.link(target, icon);
      break;
    }

    for (file in source.files())
    {
      final target:Null<String> = pathOf(file);
      if (target != null && target != file) layer.link(target, file);
    }
    for (folder in ['assets', 'patches', 'addons', 'variants'].concat(workFolders))
      if (source.isFolder(folder)) layer.hide(folder);
    return layer;
  }

  static function report(id:String, issues:Array<ModManifestIssue>):Void
  {
    ModProblems.clear(id, MANIFEST);
    for (issue in issues) ModProblems.report(id, MANIFEST, issue.message, issue.serious);
  }

  public static function pathOf(file:String):Null<String>
  {
    final slash:Int = file.indexOf('/');
    if (slash < 0) return file;
    final top:String = file.substr(0, slash).toLowerCase();
    final rest:String = file.substr(slash + 1);
    switch (top)
    {
      case 'assets':
        return rest;
      case 'patches':
        final next:Int = rest.indexOf('/');
        if (next < 0) return null;
        final kind:String = rest.substr(0, next).toLowerCase();
        for (patch in PATCHES)
          if (patch.name == kind) return patch.folder() + '/' + withoutAssets(rest.substr(next + 1));
        return null;
      case 'addons' | 'variants':
        final next:Int = rest.indexOf('/');
        if (next < 0) return null;
        final inside:Null<String> = pathOf(rest.substr(next + 1));
        return inside == null ? null : '${top == 'addons' ? PolymodConfig.compatFolder : PolymodConfig.variantRoot}/${rest.substr(0, next)}/$inside';
      default:
        return workFolders.contains(top) ? null : file;
    }
  }

  static function withoutAssets(path:String):String
  {
    return path.toLowerCase().startsWith('assets/') ? path.substr(7) : path;
  }

  public static function sourceOf(path:String):String
  {
    final slash:Int = path.indexOf('/');
    final top:String = slash < 0 ? path : path.substr(0, slash);
    final rest:String = slash < 0 ? '' : path.substr(slash + 1);
    for (patch in PATCHES)
      if (top == patch.folder()) return 'patches/${patch.name}/$rest';
    if (top == PolymodConfig.compatFolder || top == PolymodConfig.variantRoot)
    {
      final next:Int = rest.indexOf('/');
      return '${top == PolymodConfig.compatFolder ? 'addons' : 'variants'}/' + (next < 0 ? rest : rest.substr(0, next) + '/' + sourceOf(rest.substr(next + 1)));
    }
    if (slash < 0 || top.startsWith('_') || top == 'scripts' || top == 'languages' || top == 'assets') return path;
    return 'assets/$path';
  }
}
