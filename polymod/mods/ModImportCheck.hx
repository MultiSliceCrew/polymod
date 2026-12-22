package polymod.mods;

import polymod.hscript._internal.PolymodScriptClass;

using StringTools;

typedef UnresolvedImport =
{
  /**
   * The imported path, such as `funkin.play.character.NeneState`.
   */
  var path:String;

  /**
   * The script that imports it.
   */
  var file:String;

  /**
   * The line of the import, starting at 1.
   */
  var line:Int;
}

/**
 * Finds the imports in mod scripts that the game cannot provide: classes, enums and abstracts that are not compiled in,
 * not aliased with `Polymod.addImportAlias` and not defined by any loaded scripted class or enum.
 * Each one would fail when its script runs, so the list shows what a mod needs before playing it.
 */
class ModImportCheck
{
  static final IMPORT:EReg = ~/^\s*import\s+([A-Za-z_][A-Za-z0-9_.]*?)(\.\*)?(\s+(as|in)\s+[A-Za-z_][A-Za-z0-9_]*)?\s*;/;

  /**
   * Import prefixes that are never reported, such as packages that only exist at compile time.
   */
  public static var ignoredPrefixes:Array<String> = ['haxe.macro.'];

  /**
   * Whether an import path resolves to something scripts can use.
   */
  public static function canResolve(path:String):Bool
  {
    for (prefix in ignoredPrefixes)
      if (path.startsWith(prefix)) return true;
    path = PolymodScriptClass.redirectPath(path);
    final parts:Array<String> = path.split('.');
    final candidates:Array<String> = [path];
    if (parts.length > 2) candidates.push(parts.slice(0, -2).concat([parts[parts.length - 1]]).join('.'));
    for (candidate in candidates)
    {
      if (PolymodScriptClass.importOverrides.exists(candidate)) return PolymodScriptClass.importOverrides.get(candidate) != null;
      if (PolymodScriptClass.abstractClassImpls.exists(candidate)) return true;
      if (PolymodScriptClass.classTypedefs.exists(candidate) || PolymodScriptClass.enumTypedefs.exists(candidate)) return true;
      if (Type.resolveClass(candidate) != null || Type.resolveEnum(candidate) != null) return true;
      if (scriptedTypeExists(candidate)) return true;
    }
    if (parts.length > 1)
    {
      final host:String = parts.slice(0, -1).join('.');
      final hostName:String = parts[parts.length - 2];
      if (hostName.length > 0 && hostName.charAt(0).toUpperCase() == hostName.charAt(0) && Type.resolveClass(host) != null) return true;
    }
    return false;
  }

  /**
   * The imports of one script that do not resolve.
   */
  public static function checkSource(source:String, file:String):Array<UnresolvedImport>
  {
    final result:Array<UnresolvedImport> = [];
    if (source == null) return result;
    final lines:Array<String> = source.split('\n');
    for (i in 0...lines.length)
    {
      final line:String = lines[i];
      if (line.indexOf('import') < 0 || !IMPORT.match(line)) continue;
      if (IMPORT.matched(2) != null) continue;
      final path:String = IMPORT.matched(1);
      if (!canResolve(path)) result.push({path: path, file: file, line: i + 1});
    }
    return result;
  }

  /**
   * Checks every script of a loaded mod. `files` lists the script paths inside the mod and `read` returns their text.
   */
  public static function checkFiles(files:Array<String>, read:String->Null<String>):Array<UnresolvedImport>
  {
    final result:Array<UnresolvedImport> = [];
    for (file in files)
    {
      final lower:String = file.toLowerCase();
      if (!isScript(lower)) continue;
      for (entry in checkSource(read(file), file))
        result.push(entry);
    }
    return result;
  }

  /**
   * The distinct unresolved paths, most used first.
   */
  public static function summarize(list:Array<UnresolvedImport>):Array<{path:String, count:Int}>
  {
    final counts:Map<String, Int> = [];
    for (entry in list)
      counts.set(entry.path, (counts.get(entry.path) ?? 0) + 1);
    final result:Array<{path:String, count:Int}> = [for (path => count in counts) {path: path, count: count}];
    result.sort((a, b) -> a.count == b.count ? Reflect.compare(a.path, b.path) : b.count - a.count);
    return result;
  }

  static function isScript(lower:String):Bool
  {
    for (extension in PolymodConfig.scriptClassExt)
    {
      final clean:String = extension.trim().toLowerCase();
      if (clean.length > 0 && lower.endsWith(clean.startsWith('.') ? clean : '.$clean')) return true;
    }
    return lower.endsWith('.hxc') || lower.endsWith('.hscript');
  }

  @:access(polymod.hscript._internal.Interp)
  static function scriptedTypeExists(path:String):Bool
  {
    return polymod.hscript._internal.Interp._scriptClassDescriptors.exists(path)
      || polymod.hscript._internal.Interp._scriptEnumDescriptors.exists(path);
  }
}
