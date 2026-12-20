package polymod.mods;

import polymod.Polymod;

typedef ModFileConflict =
{
  var file:String;
  var mods:Array<String>;
  var winner:String;

  /**
   * Every mod ships the same bytes, so whichever wins changes nothing. Only filled when content was checked.
   */
  var ?identical:Bool;
}

typedef ModScriptClassConflict =
{
  var className:String;
  var files:Array<String>;
  var mods:Array<String>;
  var winner:Null<String>;
}

typedef ModPatchInfo =
{
  var file:String;
  var mods:Array<String>;
  var kind:String;
}

class ModConflicts
{
  static final APPEND_FOLDER:String = '_append/';
  static final MERGE_FOLDER:String = '_merge/';

  public static function providers(file:String, ?mods:Array<String>):Array<String>
  {
    final target:String = normalize(file);
    return [for (id in modIds(mods)) if (filesOf(id).contains(target)) id];
  }

  public static function ownerOf(file:String, ?mods:Array<String>):Null<String>
  {
    final list:Array<String> = providers(file, mods);
    return list.length == 0 ? null : list[list.length - 1];
  }

  /**
   * Files provided by more than one mod. With `checkContent`, each conflict also says whether the copies are identical.
   */
  public static function conflicts(?mods:Array<String>, ?prefix:String, checkContent:Bool = false):Array<ModFileConflict>
  {
    final owners:Map<String, Array<String>> = [];
    final order:Array<String> = [];
    for (id in modIds(mods))
    {
      for (file in filesOf(id))
      {
        if (isSpecial(file) || (prefix != null && !StringTools.startsWith(file, prefix))) continue;
        var list:Null<Array<String>> = owners.get(file);
        if (list == null)
        {
          list = [];
          owners.set(file, list);
          order.push(file);
        }
        list.push(id);
      }
    }
    order.sort((a, b) -> a < b ? -1 : (a > b ? 1 : 0));
    final result:Array<ModFileConflict> = [
      for (file in order)
      {
        final list:Array<String> = owners.get(file);
        if (list.length > 1) {file: file, mods: list, winner: list[list.length - 1]};
      }
    ];
    if (checkContent)
      for (conflict in result)
        conflict.identical = sameContent(conflict.file, conflict.mods);
    return result;
  }

  /**
   * Conflicts where the copies differ, which are the ones that change what the player sees.
   */
  public static function realConflicts(?mods:Array<String>, ?prefix:String):Array<ModFileConflict>
  {
    return conflicts(mods, prefix, true).filter(conflict -> conflict.identical != true);
  }

  /**
   * Script classes defined by more than one mod. Only the last one registered is used, so the others never run.
   */
  public static function scriptClasses():Array<ModScriptClassConflict>
  {
    final result:Array<ModScriptClassConflict> = [];
    final names:Array<String> = [for (name in polymod.hscript._internal.Interp.scriptClassDuplicates.keys()) name];
    names.sort((a, b) -> a < b ? -1 : (a > b ? 1 : 0));
    for (name in names)
    {
      final files:Array<String> = [for (origin in polymod.hscript._internal.Interp.scriptClassDuplicates.get(name)) unwrapOrigin(origin)];
      final owners:Array<String> = [];
      for (file in files)
      {
        final id:Null<String> = Polymod.getModIdOf(file);
        owners.push(id ?? 'game');
      }
      result.push({className: name, files: files, mods: owners, winner: owners.length > 0 ? owners[owners.length - 1] : null});
    }
    return result;
  }

  static function sameContent(file:String, mods:Array<String>):Bool
  {
    final fileSystem:Null<polymod.fs.PolymodFileSystem.IFileSystem> = try Polymod.getFileSystem() catch (_:Dynamic) null;
    if (fileSystem == null) return false;
    var first:Null<String> = null;
    for (id in mods)
    {
      final bytes:Null<haxe.io.Bytes> = try fileSystem.getFileBytesByModId(file, id) catch (_:Dynamic) null;
      if (bytes == null) return false;
      final digest:String = haxe.crypto.Sha1.make(bytes).toHex();
      if (first == null) first = digest;
      else if (first != digest) return false;
    }
    return first != null;
  }

  static function unwrapOrigin(origin:String):String
  {
    final open:Int = origin.indexOf('(');
    return open >= 0 && StringTools.endsWith(origin, ')') ? origin.substring(open + 1, origin.length - 1) : origin;
  }

  public static function patches(?mods:Array<String>):Array<ModPatchInfo>
  {
    final found:Map<String, ModPatchInfo> = [];
    final order:Array<String> = [];
    for (id in modIds(mods))
    {
      for (file in filesOf(id))
      {
        final kind:Null<String> = StringTools.startsWith(file, APPEND_FOLDER) ? 'append' : (StringTools.startsWith(file, MERGE_FOLDER) ? 'merge' : null);
        if (kind == null) continue;
        final target:String = file.substr(kind == 'append' ? APPEND_FOLDER.length : MERGE_FOLDER.length);
        final key:String = kind + ':' + target;
        var info:Null<ModPatchInfo> = found.get(key);
        if (info == null)
        {
          info = {file: target, mods: [], kind: kind};
          found.set(key, info);
          order.push(key);
        }
        info.mods.push(id);
      }
    }
    return [for (key in order) found.get(key)];
  }

  public static function overriddenBy(modId:String, ?mods:Array<String>):Array<ModFileConflict>
  {
    return conflicts(mods).filter(conflict -> conflict.mods.contains(modId) && conflict.winner != modId);
  }

  public static function overrides(modId:String, ?mods:Array<String>):Array<ModFileConflict>
  {
    return conflicts(mods).filter(conflict -> conflict.winner == modId);
  }

  public static function summary(?mods:Array<String>, checkContent:Bool = false):String
  {
    final list:Array<ModFileConflict> = conflicts(mods, null, checkContent);
    final classes:Array<ModScriptClassConflict> = mods == null ? scriptClasses() : [];
    if (list.length == 0 && classes.length == 0) return 'No file conflicts between mods.';
    final lines:Array<String> = [];
    if (list.length > 0)
    {
      lines.push('${list.length} files are provided by more than one mod:');
      for (conflict in list)
        lines.push('  ${conflict.file}: ${conflict.mods.join(" < ")} (uses ${conflict.winner})' + (conflict.identical == true ? ', identical' : ''));
    }
    if (classes.length > 0)
    {
      lines.push('${classes.length} script classes are defined more than once:');
      for (conflict in classes)
        lines.push('  ${conflict.className}: ${conflict.mods.join(" < ")} (uses ${conflict.winner})');
    }
    return lines.join('\n');
  }

  static function modIds(?mods:Array<String>):Array<String>
  {
    if (mods != null) return mods;
    return [for (mod in Polymod.getLoadedMods()) mod.id];
  }

  static function filesOf(modId:String):Array<String>
  {
    return [for (file in Polymod.listFilesOfMod(modId)) normalize(file)];
  }

  static function normalize(file:String):String
  {
    var result:String = StringTools.replace(file, '\\', '/');
    while (StringTools.startsWith(result, './'))
      result = result.substr(2);
    while (StringTools.startsWith(result, '/'))
      result = result.substr(1);
    return result;
  }

  static function isSpecial(file:String):Bool
  {
    return StringTools.startsWith(file, APPEND_FOLDER) || StringTools.startsWith(file, MERGE_FOLDER) || file.indexOf('/') < 0 && StringTools.startsWith(file, '_polymod');
  }
}
