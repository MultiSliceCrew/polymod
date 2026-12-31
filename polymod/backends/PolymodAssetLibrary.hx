package polymod.backends;

import haxe.io.Path;
import haxe.io.Bytes;
import polymod.Polymod.Framework as PolymodFramework;
import polymod.PolymodAssets.PolymodAssetType;
import polymod.format.ParseRules;
import polymod.fs.PolymodFileSystem.IFileSystem;
import polymod.util.Util;
import polymod.Polymod.FrameworkParams;
#if firetongue
import firetongue.FireTongue;
#end
#if lime
import lime.app.Future;
#end
#if openfl
import openfl.text.Font;
#end
import polymod.fs.ModFileIndex;
import polymod.util.ThreadSafety.SafeMap;

using StringTools;



/**
 * Initialized when Polymod mods are loaded, and handles retrieving assets from currently loading mods.
 */
@:allow(polymod.Polymod)
@:access(polymod.PolymodAssets)
class PolymodAssetLibrary
{
  public var backend(default, null):IBackend;
  public var fileSystem(default, null):IFileSystem;

  public var assetTypes(default, null):Map<String, PolymodAssetType>;
  public var typeLibraries(default, null):Map<String, Array<String>>;

  public var assetPrefix(default, null):String = "assets/";
  public var modIds:Array<String> = [];
  public var modDirs:Array<String> = [];

  /**
   * Mod folders that win over every other loaded mod when they contain a file, last one first.
   * Used to give the assets of the mod being played priority, like Psych Engine does.
   */
  public var focusDirs:Array<String> = [];

  public function clearTextCache():Void
  {
    textCache.clear();
  }
  public var ignoredFiles:Array<String> = [];
  public var modIgnoreById(default, set):Map<String, Array<String>> = new Map();

  var ignoresFiles:Bool = false;

  function set_modIgnoreById(value:Map<String, Array<String>>):Map<String, Array<String>>
  {
    ignoresFiles = false;
    for (patterns in value)
      if (patterns != null && patterns.length > 0) ignoresFiles = true;
    return modIgnoreById = value;
  }

  var parseRules:ParseRules;
  var frameworkParams:FrameworkParams;
  var extensions:Map<String, PolymodAssetType>;

  // Cache for directory listings to avoid repeated file system scans
  var dirCache:SafeMap<Array<String>>;
  // Fast lookup for ignored files using Map instead of array searches
  var ignoredFilesCache:SafeMap<Bool>;
  // Cache for per-mod ignored file checks
  var modIgnoredCache:SafeMap<Bool>;
  // Cache for file existence checks
  var fileExistsCache:SafeMap<Bool>;
  var fileIndexes:Map<String, ModFileIndex> = [];
  var modVariants:Map<String, Array<String>> = [];
  // Cache for asset types to avoid repeated extension parsing
  var assetTypeCache:SafeMap<PolymodAssetType>;
  // Pre-built list of all available files across all mods
  var allFilesCache:Null<Array<String>> = null;
  // Cache for processed text files
  var textCache:SafeMap<String>;

  #if firetongue
  private var tongue:FireTongue = null;

  /**
   * The directory where all the FireTongue locales are stored.
   */
  public var rawTongueDirectory(default, null):String = null;

  /**
   * The directory where the current locale's FireTongue files are stored.
   */
  public var localePrefix(default, null):String = null;

  /**
   * The directory where the current locale's FireTongue localized assets are stored.
   *
   * Prefix asset paths with this string to get a localized version of the asset.
   */
  public var localeAssetPrefix(default, null):String = null;
  #end

  // Private constructor, use PolymodAssetLibrary.build() instead!
  function new(backend:IBackend, fileSystem:IFileSystem,
    modIds:Array<String>, modDirs:Array<String>,
    parseRules:ParseRules,
    frameworkParams:FrameworkParams,
    ignoredFiles:Array<String>,
    extensionMap:Map<String, PolymodAssetType>,
    assetPrefix:String = 'assets/',
    ?modIgnoreById:Map<String, Array<String>>,

    #if firetongue
    ?firetongue:FireTongue,
    #end
    )
  {
    dirCache = new SafeMap<Array<String>>();
    ignoredFilesCache = new SafeMap<Bool>();
    modIgnoredCache = new SafeMap<Bool>();
    fileExistsCache = new SafeMap<Bool>();
    assetTypeCache = new SafeMap<PolymodAssetType>();
    textCache = new SafeMap<String>();

    this.backend = backend;

    this.fileSystem = fileSystem;
    this.modIds = modIds;
    this.modDirs = modDirs;
    this.parseRules = parseRules;
    this.frameworkParams = frameworkParams;
    this.ignoredFiles = ignoredFiles.copy();
    this.modIgnoreById = modIgnoreById ?? new Map<String, Array<String>>();
    this.extensions = extensionMap;
    this.assetPrefix = assetPrefix;

    #if firetongue
    tongue = firetongue;
    if (tongue != null)
    {
      // Call when we build the asset library then again each time we change locale.
      onFireTongueLoad();
      tongue.addFinishedCallback(onFireTongueLoad);
    }
    #end

    backend.clearCache();
    init();

    buildAllFilesCache();
    active = this;
  }

  public static var active(default, null):Null<PolymodAssetLibrary> = null;

  public var redirects(default, null):Map<String, Map<String, String>> = [];

  public var folderRedirects(default, null):Map<String, Array<{from:String, to:String}>> = [];

  public var redirectCount(default, null):Int = 0;

  public static final MAX_REDIRECT_DEPTH:Int = 8;

  public static function fallbackId(id:String):String
  {
    id = unscope(id);
    final library:Null<PolymodAssetLibrary> = active;
    if (library == null || library.redirectCount == 0) return id;
    final colon:Int = id.indexOf(':');
    final head:String = colon > 0 ? id.substr(0, colon + 1) : '';
    final rest:String = colon > 0 ? id.substr(colon + 1) : id;
    final stripped:String = library.stripAssetsPrefix(rest);
    final target:Null<String> = library.redirectOf(stripped);
    if (target == null) return id;
    return head + rest.substr(0, rest.length - stripped.length) + target;
  }

  public function redirectOf(stripped:String):Null<String>
  {
    if (redirectCount == 0) return null;
    var current:String = stripped;
    var found:Null<String> = null;
    for (_ in 0...MAX_REDIRECT_DEPTH)
    {
      final next:Null<String> = winningRedirect(current);
      if (next == null || next == current || next == stripped) break;
      found = next;
      current = next;
    }
    return found;
  }

  function winningRedirect(stripped:String):Null<String>
  {
    var i:Int = modDirs.length;
    while (i-- > 0)
    {
      final dir:String = modDirs[i];
      if (modHasFile(dir, stripped) || variantPath(dir, stripped) != null) return null;
      final map:Null<Map<String, String>> = redirects.get(dir);
      if (map != null && map.exists(stripped)) return map.get(stripped);
      final folders:Null<Array<{from:String, to:String}>> = folderRedirects.get(dir);
      if (folders != null)
      {
        for (entry in folders)
          if (stripped.startsWith(entry.from)) return entry.to + stripped.substr(entry.from.length);
      }
    }
    return null;
  }

  public var conditionalFolders(default, null):Map<String, Array<ConditionalFolder>> = [];

  public var activeFolders(default, null):Map<String, Array<String>> = [];

  var activeFolderCount:Int = 0;

  var conditionsReady:Bool = false;

  final replacements:Map<String, Array<String>> = [];

  inline function hasOverlays():Bool
  {
    return activeFolderCount > 0 || PolymodConfig.variants.length > 0;
  }

  function loadConditions(modDir:String, files:Array<String>):Void
  {
    final folders:Array<ConditionalFolder> = [];
    final path:String = Util.pathJoin(modDir, PolymodConfig.conditionsFile);
    if (cachedFileSystemExists(path))
    {
      final data:Dynamic = polymod.format.JsonTolerant.tryParse(fileSystem.getFileContent(path));
      if (data == null || !Reflect.isObject(data)) Polymod.warning(MOD_LOAD_FAILED, 'Could not read the conditions of $modDir, the file is not valid JSON.');
      else
      {
        for (key in Reflect.fields(data))
        {
          final folder:String = Path.removeTrailingSlashes(Util.cleanSlashes(key));
          if (folder.length > 0) folders.push({folder: folder, condition: Reflect.field(data, key), files: []});
        }
      }
    }

    final compat:String = PolymodConfig.compatFolder + '/';
    for (file in files)
    {
      if (!file.startsWith(compat)) continue;
      final slash:Int = file.indexOf('/', compat.length);
      if (slash == -1) continue;
      final folder:String = file.substr(0, slash);
      if (Lambda.exists(folders, entry -> entry.folder == folder)) continue;
      folders.push({folder: folder, condition: 'mod:' + folder.substr(compat.length), files: []});
    }

    if (folders.length > 0) conditionalFolders.set(modDir, folders);
  }

  function conditionalFolderOf(modDir:String, file:String):Null<ConditionalFolder>
  {
    final folders:Null<Array<ConditionalFolder>> = conditionalFolders.get(modDir);
    if (folders == null) return null;
    var found:Null<ConditionalFolder> = null;
    for (entry in folders)
      if (file.startsWith(entry.folder + '/') && (found == null || entry.folder.length > found.folder.length)) found = entry;
    return found;
  }

  function isFolderActive(modDir:String, entry:ConditionalFolder):Bool
  {
    try
    {
      final index:Int = modDirs.indexOf(modDir);
      return polymod.mods.ModConditions.check(entry.condition, index >= 0 ? modIds[index] : null);
    }
    catch (e:Dynamic)
    {
      Polymod.warning(MOD_LOAD_FAILED, 'The folder "${entry.folder}" of $modDir was left out: $e');
      return false;
    }
  }

  public function refreshConditions():Bool
  {
    final wasReady:Bool = conditionsReady;
    conditionsReady = true;
    if (!conditionalFolders.keys().hasNext()) return false;

    final next:Map<String, Array<String>> = [];
    var count:Int = 0;
    var changed:Bool = false;
    for (modDir => folders in conditionalFolders)
    {
      final active:Array<String> = [for (entry in folders) if (isFolderActive(modDir, entry)) entry.folder];
      count += active.length;
      next.set(modDir, active);
      if ((activeFolders.get(modDir) ?? []).join('|') != active.join('|')) changed = true;
    }
    if (!changed) return false;

    activeFolders = next;
    activeFolderCount = count;
    if (wasReady)
    {
      clearCaches();
      init();
      resolveReplacements();
    }
    textCache.clear();
    for (modDir => folders in conditionalFolders)
    {
      final active:Array<String> = activeFolders.get(modDir) ?? [];
      for (entry in folders)
      {
        if (!active.contains(entry.folder)) continue;
        for (file in entry.files)
        {
          if (Util.isMergeOrAppend(file) || assetTypes.exists(file)) continue;
          assetTypes.set(file, getAssetType(Path.extension(file).toLowerCase()));
          typeLibraries.get('default').push(file);
        }
      }
    }
    buildAllFilesCache();
    return true;
  }

  public function resolveReplacements():Void
  {
    final wanted:Map<String, Bool> = [];
    for (files in replacements)
      for (file in files) wanted.set(replacementName(file), true);
    if (!wanted.keys().hasNext()) return;

    final candidates:Map<String, Array<String>> = [];
    for (id in backend.list(null))
    {
      final colon:Int = id.indexOf(':');
      final stripped:String = stripAssetsPrefix(colon > 0 ? id.substr(colon + 1) : id);
      if (stripped.startsWith('_')) continue;
      final name:String = replacementName(stripped);
      if (!wanted.exists(name)) continue;
      if (!candidates.exists(name)) candidates.set(name, []);
      final list:Array<String> = candidates.get(name);
      if (!list.contains(stripped)) list.push(stripped);
    }

    for (modDir => files in replacements)
    {
      for (file in files)
      {
        final path:String = file.substr(PolymodConfig.replaceFolder.length + 1);
        final extension:String = Path.extension(path).toLowerCase();
        final image:Bool = getAssetType(extension) == IMAGE;
        final end:String = '/' + (image ? Path.withoutExtension(path) : path).toLowerCase();
        final targets:Array<String> = [];
        for (id in candidates.get(replacementName(file)) ?? [])
        {
          if (image != (getAssetType(Path.extension(id).toLowerCase()) == IMAGE)) continue;
          if (!('/' + (image ? Path.withoutExtension(id) : id).toLowerCase()).endsWith(end)) continue;
          final target:String = image ? Path.withoutExtension(id) + '.' + extension : id;
          if (!targets.contains(target)) targets.push(target);
        }

        if (targets.length == 0)
          Polymod.warning(MOD_LOAD_FAILED, 'Nothing in the game is called "$path", so $modDir/$file replaces nothing.');
        else if (targets.length > 1)
          Polymod.warning(MOD_LOAD_FAILED,
            '$modDir/$file could replace ${targets.length} files. Put it in a folder with the same name as one of theirs: ${targets.slice(0, 5).join(', ')}');
        else
        {
          if (!redirects.exists(modDir)) redirects.set(modDir, []);
          redirects.get(modDir).set(targets[0], file);
          redirectCount++;
          assetTypes.set(targets[0], getAssetType(extension));
        }
      }
    }
  }

  function replacementName(file:String):String
  {
    final name:String = Path.withoutDirectory(file).toLowerCase();
    return getAssetType(Path.extension(name)) == IMAGE ? Path.withoutExtension(name) : name;
  }

  function variantPath(modDir:String, stripped:String):Null<String>
  {
    final folders:Null<Array<String>> = activeFolderCount > 0 ? activeFolders.get(modDir) : null;
    if (folders != null)
    {
      var f:Int = folders.length;
      while (f-- > 0)
      {
        final inside:String = Util.pathJoin(folders[f], stripped);
        if (modHasFile(modDir, inside)) return Util.pathJoin(modDir, inside);
      }
    }
    final list:Array<String> = PolymodConfig.variants;
    if (list.length == 0) return null;
    final present:Null<Array<String>> = indexOf(modDir) == null ? null : modVariants.get(modDir);
    if (present != null && present.length == 0) return null;
    var i:Int = list.length;
    while (i-- > 0)
    {
      if (present != null && !present.contains(list[i].toLowerCase())) continue;
      final inside:String = Util.pathJoin(Util.pathJoin(PolymodConfig.variantRoot, list[i]), stripped);
      if (modHasFile(modDir, inside)) return Util.pathJoin(modDir, inside);
    }
    return null;
  }

  public static function variantOf(file:String):Null<{variant:String, id:String}>
  {
    final root:String = PolymodConfig.variantRoot + '/';
    if (!file.startsWith(root)) return null;
    final rest:String = file.substr(root.length);
    final slash:Int = rest.indexOf('/');
    if (slash <= 0) return null;
    return {variant: rest.substr(0, slash), id: rest.substr(slash + 1)};
  }

  function loadRedirects(modDir:String):Void
  {
    final path:String = Util.pathJoin(modDir, PolymodConfig.redirectFile);
    if (!cachedFileSystemExists(path)) return;
    try
    {
      final text:Null<String> = fileSystem.getFileContent(path);
      if (text == null) return;
      final data:Dynamic = haxe.Json.parse(text);
      final map:Map<String, String> = [];
      final folders:Array<{from:String, to:String}> = [];
      for (key in Reflect.fields(data))
      {
        final value:Dynamic = Reflect.field(data, key);
        if (value == null) continue;
        final from:String = stripAssetsPrefix(Util.cleanSlashes(key));
        final to:String = stripAssetsPrefix(Util.cleanSlashes(Std.string(value)));
        if (from.length == 0 || to.length == 0 || from == to) continue;
        if (from.endsWith('/') && to.endsWith('/'))
        {
          folders.push({from: from, to: to});
          redirectCount++;
          continue;
        }
        map.set(from, to);
        redirectCount++;
      }
      folders.sort((a, b) -> b.from.length - a.from.length);
      redirects.set(modDir, map);
      if (folders.length > 0) folderRedirects.set(modDir, folders);
    }
    catch (e:Dynamic)
    {
      Polymod.warning(MOD_LOAD_FAILED, 'Could not read the redirects of $modDir: $e');
    }
  }

  /**
   * Construct a PolymodAssetLibrary based on the given parameters.
   *
   * @param params The parameters to use.
   * @return The initialized PolymodAssetLibrary instance, or `null` if initialization failed.
   */
  public static function build(params:PolymodAssetLibraryParams):Null<PolymodAssetLibrary>
  {
    var framework:Null<PolymodFramework> = params.framework;
    if (framework == null)
    {
      framework = PolymodAssets.autoDetectFramework();
      Polymod.info(FRAMEWORK_INIT, 'Framework: Autodetect, going with $framework');
    }
    else
    {
      Polymod.info(FRAMEWORK_INIT, 'Framework: User specified $framework');
    }
    var backendToUse:Null<IBackend> = null;
    #if !macro
    backendToUse = switch (framework)
    {
      case CASTLE: new polymod.backends.CastleBackend();
      case NME: new polymod.backends.NMEBackend();
      case FLIXEL: new polymod.backends.FlixelBackend();
      case OPENFL: new polymod.backends.OpenFLBackend();
      case OPENFL_WITH_NODE: new polymod.backends.OpenFLWithNodeBackend();
      case LIME: new polymod.backends.LimeBackend();
      case HEAPS: new polymod.backends.HEAPSBackend();
      case KHA: new polymod.backends.KhaBackend();
      case CERAMIC: new polymod.backends.CeramicBackend();
      case CUSTOM:
        if (params.customBackend != null)
        {
          Type.createInstance(params.customBackend, []);
        }
        else
        {
          Polymod.error(BACKEND_CUSTOM_UNDEFINED, 'customBackend was not defined!', INIT);
          null;
        }
      default: null;
    }
    #end
    if (backendToUse == null)
    {
      Polymod.error(BACKEND_INIT_FAILED, 'Could not initialize backend for framework: $framework', INIT);
      return null;
    }

    #if firetongue
    if (params.firetongue != null)
    {
      switch (framework)
      {
        case NME | HEAPS | KHA | CERAMIC | CASTLE:
          Polymod.error(
            POLYMOD_FUNCTIONALITY_NOT_IMPLEMENTED,
            'Polymod currently does not support FireTongue localization for ${framework}! Nag us on GitHub about it.',
            INIT
          );
        default:
      }
    }
    #end

    if (backendToUse.polymodLibrary != null)
    {
      backendToUse.polymodLibrary.destroy();
    }

    backendToUse.polymodLibrary = new PolymodAssetLibrary(
      backendToUse,
      params.fileSystem,
      params.modIds,
      params.modDirs,
      params.parseRules,
      params.frameworkParams,
      params.ignoredFiles,
      params.extensionMap,
      params.assetPrefix,
      params.modIgnoreById,

      #if firetongue
      params.firetongue,
      #end
    );

    if (backendToUse.init(params.frameworkParams))
    {
      // Initialization successful.
      backendToUse.polymodLibrary.resolveReplacements();
      return backendToUse.polymodLibrary;
    }
    else
    {
      return null;
    }
  }

  #if firetongue
  /**
   * Do basic initialization based on the FireTongue instance
   * Must be redone if the locale changes
   */
  function onFireTongueLoad()
  {
    if (tongue == null) return;

    rawTongueDirectory = tongue.directory;
    localePrefix = Util.pathJoin(rawTongueDirectory, tongue.locale);
    localeAssetPrefix = Util.pathJoin(localePrefix, assetPrefix);

    // Clear caches when locale changes
    clearCaches();
  }
  #end

  public function forget(ids:Array<String>, structural:Bool = false):Void
  {
    if (structural) refreshIndexes(ids);
    for (id in ids)
    {
      var stripped:String = stripAssetsPrefix(unscope(id));
      forgetText(id);
      forgetText(prependAssetsPrefix(stripped));
      forgetText(stripped);
      for (dir in modDirs)
        fileExistsCache.remove(Util.pathJoin(dir, stripped));
      fileExistsCache.remove(stripped);
    }
    for (id in ids)
    {
      if (Path.withoutDirectory(id) == PolymodConfig.redirectFile)
      {
        fileExistsCache.clear();
        redirects = [];
        folderRedirects = [];
        redirectCount = 0;
        for (dir in modDirs)
          loadRedirects(dir);
        resolveReplacements();
        break;
      }
    }
    if (structural)
    {
      dirCache.clear();
      ignoredFilesCache.clear();
      assetTypeCache.clear();
      allFilesCache = null;
    }
  }

  function refreshIndexes(ids:Array<String>):Void
  {
    if (Std.isOfType(fileSystem, polymod.fs.CachedFileSystem)) (cast fileSystem : polymod.fs.CachedFileSystem).clear();
    for (index in fileIndexes)
    {
      final added:Array<String> = [];
      final removed:Array<String> = [];
      for (id in ids)
      {
        final stripped:String = stripAssetsPrefix(unscope(id));
        final path:String = Util.pathJoin(index.root, stripped);
        if (!fileSystem.exists(path)) removed.push(stripped);
        else if (!fileSystem.isDirectory(path)) added.push(stripped);
      }
      index.update(added, removed);
      indexVariants(index);
    }
  }

  final extendedBy:SafeMap<Array<String>> = new SafeMap<Array<String>>();

  #if target.threaded
  final extendingChains:sys.thread.Tls<Array<String>> = new sys.thread.Tls<Array<String>>();
  #else
  final extendingChain:Array<String> = [];
  #end

  function currentChain():Array<String>
  {
    #if target.threaded
    if (extendingChains.value == null) extendingChains.value = [];
    return extendingChains.value;
    #else
    return extendingChain;
    #end
  }

  function forgetText(id:String):Void
  {
    textCache.remove(id);
    textCache.remove(PolymodConfig.mergeFolder + id);
    final children:Null<Array<String>> = extendedBy.get(id);
    if (children == null) return;
    extendedBy.remove(id);
    for (child in children)
      forgetText(child);
  }

  function extendText(id:String, text:String):String
  {
    if (!PolymodConfig.jsonExtends || !polymod.format.JsonExtends.mayExtend(text, id)) return text;

    final rest:String = id.substr(id.indexOf(':') + 1);
    final stripped:String = stripAssetsPrefix(rest);
    final head:String = id.substr(0, id.length - stripped.length);
    final format:Null<polymod.format.BaseParseFormat> = parseRules.get(stripped) ?? parseRules.get('json') ?? parseRules.get('.json');
    if (format == null) return text;

    final extending:Array<String> = currentChain();
    if (extending.contains(id))
    {
      Polymod.warning(ASSET_MERGE_FAILED, 'These files extend each other in a circle: ${extending.concat([id]).join(' -> ')}');
      return text;
    }
    extending.push(id);
    var result:String = text;
    try
    {
      result = polymod.format.JsonExtends.apply(text, stripped, parent ->
      {
        final parentId:String = head + parent;
        if (extending.contains(parentId))
        {
          Polymod.warning(ASSET_MERGE_FAILED, 'These files extend each other in a circle: ${extending.concat([parentId]).join(' -> ')}');
          return null;
        }
        if (!extendedBy.exists(parentId)) extendedBy.set(parentId, []);
        final children:Array<String> = extendedBy.get(parentId);
        if (!children.contains(id)) children.push(id);
        if (backend.exists(parentId)) return getText(parentId);
        Polymod.warning(ASSET_MERGE_FAILED, '$stripped extends "$parent", which does not exist.');
        return null;
      }, (base, patch) -> format.merge(base, patch, stripped));
    }
    catch (e:Dynamic)
    {
      Polymod.warning(ASSET_MERGE_FAILED, 'Could not extend $id: $e');
    }
    extending.remove(id);
    return result;
  }

  function mergeConditionalText(id:String, text:String, index:Int):String
  {
    final folders:Null<Array<String>> = activeFolders.get(modDirs[index]);
    if (folders == null) return text;
    final stripped:String = stripAssetsPrefix(id.substr(id.indexOf(':') + 1));
    for (folder in folders)
    {
      final root:String = Util.pathJoin(modDirs[index], folder);
      final mergePath:String = Util.pathJoin(root, Util.pathJoin(PolymodConfig.mergeFolder, stripped));
      if (cachedFileSystemExists(mergePath)) text = Util.mergeText(text, stripped, modIds[index], (_, _) -> fileSystem.getFileContent(mergePath), parseRules);
      final appendPath:String = Util.pathJoin(root, Util.pathJoin(PolymodConfig.appendFolder, stripped));
      if (cachedFileSystemExists(appendPath)) text = Util.appendText(text, stripped, modIds[index], (_, _) -> fileSystem.getFileContent(appendPath), parseRules);
    }
    return text;
  }

  function clearCaches():Void
  {
    fileIndexes = [];
    modVariants = [];
    dirCache.clear();
    ignoredFilesCache.clear();
    modIgnoredCache.clear();
    fileExistsCache.clear();
    assetTypeCache.clear();
    allFilesCache = null;
    textCache.clear();
  }

  /**
   * For the given base text, apply any merge and append operations provided by mods.
   * For example, `json` files may have JSONPatch files to apply.
   *
   * @param id The asset ID for the text.
   * @param modText The base value of the text.
   * @return The merged and appended text.
   */
  /**
   * Finds a modded image under one of `PolymodConfig.imageAliases` when the exact ID is missing.
   */
  public function resolveImageAlias(id:String):Null<String>
  {
    if (check(id)) return id;
    final extension = haxe.io.Path.extension(id).toLowerCase();
    if (PolymodConfig.imageAliases.length == 0 || !PolymodConfig.imageAliases.contains(extension)) return null;
    final stem = haxe.io.Path.withoutExtension(id);
    for (alias in PolymodConfig.imageAliases)
    {
      if (alias == extension) continue;
      final candidate = '$stem.$alias';
      if (check(candidate)) return candidate;
    }
    return null;
  }

  public function hasImageAppends(id:String):Bool
  {
    if (!PolymodConfig.appendImages) return false;
    for (modId in modIds)
      if (fileSystem.exists(Util.pathAppend(id, fileSystem.scanModDirectoriesForId(modId)))) return true;
    return false;
  }

  #if lime
  /**
   * Draws every enabled mod's `_append` copy of an image over `image`, in load order.
   */
  public function appendImages(id:String, image:lime.graphics.Image):lime.graphics.Image
  {
    if (image == null || !PolymodConfig.appendImages) return image;
    var result = image;
    final stripped = Util.stripPrefix(id);
    for (modId in modIds)
    {
      final modDir = fileSystem.scanModDirectoriesForId(modId);
      if (!fileSystem.exists(Util.pathAppend(id, modDir))) continue;
      final bytes = fileSystem.getFileBytes(Util.pathAppend(id, modDir));
      if (bytes == null) continue;
      var top = lime.graphics.Image.fromBytes(bytes);
      if (top == null && PolymodConfig.imageDecoder != null) top = PolymodConfig.imageDecoder(bytes, Util.pathAppend(id, modDir));
      if (top == null) continue;

      var x = 0;
      var y = 0;
      var replace = false;
      final settingsPath = Util.pathAppend(stripped + '.json', modDir);
      if (fileSystem.exists(settingsPath))
      {
        final settings:Dynamic = polymod.format.JsonTolerant.tryParse(fileSystem.getFileContent(settingsPath));
        if (settings != null)
        {
          x = Std.int(Reflect.field(settings, 'x') ?? 0);
          y = Std.int(Reflect.field(settings, 'y') ?? 0);
          replace = Reflect.field(settings, 'replace') == true;
        }
      }
      result = polymod.util.ImageCompose.overlay(result, top, x, y, replace);
    }
    return result;
  }
  #end

  public function mergeAndAppendText(id:String, modText:String):String
  {
    var cacheKey = PolymodConfig.mergeFolder + id;
    if (PolymodConfig.enableTextCache && textCache.exists(cacheKey))
    {
      return textCache.get(cacheKey);
    }

    modText = extendText(id, modText);

    if (activeFolderCount == 0) modText = Util.mergeAndAppendText(modText, id, modIds, getTextDirectly, fileSystem, parseRules);
    else
    {
      for (i in 0...modIds.length)
      {
        modText = Util.mergeAndAppendText(modText, id, [modIds[i]], getTextDirectly, fileSystem, parseRules);
        modText = mergeConditionalText(id, modText, i);
      }
    }

    if (PolymodConfig.enableTextCache)
    {
      textCache.set(cacheKey, modText);
    }

    return modText;
  }

  /**
   * Determine the PolymodAssetType based on the provided extension map.
   * This can include default extension mappings as well as ones provided by the game.
   *
   * @param ext The extension to check.
   * @return The matching `PolymodAssetType`, or `UNKNOWN` if the asset type isn't found.
   */
  public function getAssetType(ext:String):PolymodAssetType
  {
    ext = ext.toLowerCase();

    if (assetTypeCache.exists(ext))
    {
      return assetTypeCache.get(ext);
    }

    var result:PolymodAssetType = BYTES;
    if (extensions != null && extensions.exists(ext))
    {
      result = extensions.get(ext);
    }

    assetTypeCache.set(ext, result);
    return result;
  }

  /**
   * Fetch bytes directly from the file system.
   * Ignores any modded asset replacements, but ignores merging and appending.
   *
   * @param id The asset ID of the file.
   * @param modId A specific mod ID to fetch from.
   * @return The bytes of the modded asset, or `null` if the asset couldn't be fetched.
   */
  public function getBytesDirectly(id:String, modId:String = ''):Null<haxe.io.Bytes>
  {
    if (modId != '')
    {
      if (checkDirectly(id, modId))
      {
        var idStripped = stripAssetsPrefix(id);
        return fileSystem.getFileBytesByModId(idStripped, modId);
      }
      else
      {
        return null;
      }
    }
    else
    {
      return fileSystem.getFileBytes(id);
    }
  }

  /**
   * Fetch text directly from the file system.
   * Queries for any modded asset replacements, but ignores merging and appending.
   *
   * @param id The asset ID of the file.
   * @param modId A specific mod to fetch from.
   * @return The text of the modded asset, or `null` if the asset couldn't be fetched.
   */
  public function getTextDirectly(id:String, modId:String):Null<String>
  {
    var bytes:Null<haxe.io.Bytes> = getBytesDirectly(id, modId);

    return (bytes == null) ? null : bytes.getString(0, bytes.length);
  }

  #if (openfl && !nme)
  /**
   * Fetch text directly from the file system.
   * Queries for any modded asset replacements, but ignores merging and appending.
   *
   * @param id The asset ID of the file.
   * @param modId A specific mod to fetch from.
   * @return The text of the modded asset, or `null` if the asset couldn't be fetched.
   */
  public function getBitmapDataDirectly(id:String, modId:String):Null<openfl.display.BitmapData>
  {
    var bytes:Null<haxe.io.Bytes> = getBytesDirectly(id, modId);

    return (bytes == null) ? null : openflBitmapDataFromBytes(bytes);
  }

  function openflBitmapDataFromBytes(bytes:haxe.io.Bytes):openfl.display.BitmapData
  {
    var image = lime.graphics.Image.fromBytes(bytes);
    var bitmapData = openfl.display.BitmapData.fromImage(image);
    return bitmapData;
  }

  /**
   * Fetch text directly from the file system.
   * Queries for any modded asset replacements, but ignores merging and appending.
   *
   * @param id The asset ID of the file.
   * @param modId A specific mod to fetch from.
   * @return The text of the modded asset, or `null` if the asset couldn't be fetched.
   */
  public function getSoundDirectly(id:String, modId:String):Null<openfl.media.Sound>
  {
    var bytes:Null<haxe.io.Bytes> = getBytesDirectly(id, modId);

    return (bytes == null) ? null : openflSoundFromBytes(bytes);
  }

  function openflSoundFromBytes(bytes:haxe.io.Bytes):openfl.media.Sound
  {
    var audioBuffer = lime.media.AudioBuffer.fromBytes(bytes);
    var sound = openfl.media.Sound.fromAudioBuffer(audioBuffer);
    return sound;
  }
  #end

  /**
   * Determine if a file with the given ID exists.
   * Queries both base assets and all loaded mods.
   *
   * @param id The asset ID to query existance of.
   * @return Whether the asset exists.
   */
  public function exists(id:String):Bool
  {
    return backend.exists(id);
  }

  /**
   * Get the mod directory based on the mod ID.
   *
   * @param modId The ID of the mod to look for.
   * @return The directory path where the mod was found, or `null` if not found.
   */
  public function getModDirectory(modId:String):Null<String>
  {
    return fileSystem.scanModDirectoriesForId(modId);
  }

  /**
   * Attempts to load an asset synchronously, as string text.
   * Fetches from both base assets and all loaded mods.
   *
   * @param id The asset ID to load.
   * @return The string text for the file.
   */
  public function getText(id:String):String
  {
    if (PolymodConfig.enableTextCache && textCache.exists(id))
    {
      return textCache.get(id);
    }

    var result = backend.getText(id);

    if (PolymodConfig.enableTextCache && result != null)
    {
      textCache.set(id, result);
    }

    return result;
  }

  /**
   * Attempt to load an asset synchronously, as byte data.
   * Fetches from both base assets and all loaded mods.
   *
   * @param id The asset ID to query existance of.
   * @return The byte data for the file
   */
  public function getBytes(id:String):Bytes
  {
    return backend.getBytes(id);
  }

  #if lime
  /**
   * Attempt to load an asset asynchronously, as byte data.
   * Fetches from both base assets and all loaded mods.
   *
   * @param id The asset ID to query existance of.
   * @return The byte data for the file
   */
  public function loadBytes(id:String):Future<Bytes>
  {
    return backend.loadBytes(id);
  }

  /**
   * Asynchronously fetch bytes directly from the file system.
   * Ignores any modded asset replacements, and ignores merging and appending.
   *
   * @param id The asset ID of the file.
   * @param modId A specific mod ID to fetch from.
   * @return The bytes of the modded asset, or `null` if the asset couldn't be fetched.
   */
  public function loadBytesDirectly(id:String, modId:String = ''):Future<haxe.io.Bytes>
  {
    if (modId != '')
    {
      if (checkDirectly(id, modId))
      {
        var idStripped = stripAssetsPrefix(id);
        return fileSystem.loadFileBytesByModId(idStripped, modId);
      }
      else
      {
        return null;
      }
    }
    else
    {
      return fileSystem.loadFileBytes(id);
    }
  }

  /**
   * Attempts to load an asset asynchronously, as string text.
   * Fetches from both base assets and all loaded mods.
   *
   * @param id The asset ID to load.
   * @return A Future, which provides the string text for the file when asset loading completes.
   */
  public function loadText(id:String):Future<String>
  {
    return backend.loadText(id);
  }

  /**
   * Asynchronously fetch string text directly from the file system.
   * Ignores any modded asset replacements, and ignores merging and appending.
   *
   * @param id The asset ID of the file.
   * @param modId A specific mod ID to fetch from.
   * @return A Future, which provides the string text for the file when asset loading completes.
   */
  public function loadTextDirectly(id:String, modId:String = ''):Future<String>
  {
    return loadBytesDirectly(id, modId).then((bytes:Bytes) -> {
      return Future.withValue(bytes.getString(0, bytes.length));
    });
  }

  #if openfl
  /**
   * Attempts to load an asset synchronously, as bitmap data.
   * Fetches from both base assets and all loaded mods.
   *
   * @param id The asset ID to load.
   * @return The bitmap data for the file.
   */
  public function getBitmapData(id:String):openfl.display.BitmapData
  {
    return backend.getBitmapData(id);
  }

  /**
   * Attempts to load an asset asynchronously, as bitmap data.
   * Fetches from both base assets and all loaded mods.
   *
   * @param id The asset ID to load.
   * @return A Future, which provides the bitmap data for the file when asset loading completes.
   */
  public function loadBitmapData(id:String):Future<openfl.display.BitmapData>
  {
    return backend.loadBitmapData(id);
  }

  /**
   * Asynchronously fetch bitmap data directly from the file system.
   * Ignores any modded asset replacements, and ignores merging and appending.
   *
   * @param id The asset ID of the file.
   * @param modId A specific mod ID to fetch from.
   * @return A Future, which provides the bitmap data for the file when asset loading completes.
   */
  public function loadBitmapDataDirectly(id:String, modId:String = ''):Future<openfl.display.BitmapData>
  {
    var bytesFuture = loadBytesDirectly(id, modId);
    var imageFuture = bytesFuture.then((bytes:Bytes) -> {
      return lime.graphics.Image.loadFromBytes(bytes);
    });
    var bitmapDataFuture = imageFuture.then((image:lime.graphics.Image) -> {
      return Future.withValue(openfl.display.BitmapData.fromImage(image));
    });

    return bitmapDataFuture;
  }

  /**
   * Attempts to load an asset synchronously, as bitmap data.
   * Fetches from both base assets and all loaded mods.
   *
   * @param id The asset ID to load.
   * @return The bitmap data for the file.
   */
  public function getSound(id:String):openfl.media.Sound
  {
    return backend.getSound(id);
  }

  /**
   * Attempts to load an asset asynchronously, as sound data.
   * Fetches from both base assets and all loaded mods.
   *
   * @param id The asset ID to load.
   * @return A Future, which provides the sound data for the file when asset loading completes.
   */
  public function loadSound(id:String):Future<openfl.media.Sound>
  {
    return backend.loadSound(id);
  }

  /**
   * Asynchronously fetch sound data directly from the file system.
   * Ignores any modded asset replacements, and ignores merging and appending.
   *
   * @param id The asset ID of the file.
   * @param modId A specific mod ID to fetch from.
   * @return A Future, which provides the sound data for the file when asset loading completes.
   */
  public function loadSoundDirectly(id:String, modId:String = ''):Future<openfl.media.Sound>
  {
    var bytesFuture = loadBytesDirectly(id, modId);
    var audioBufferFuture = bytesFuture.then((bytes:Bytes) -> {
      return Future.withValue(lime.media.AudioBuffer.fromBytes(bytes));
    });
    var soundFuture = audioBufferFuture.then((audioBuffer:lime.media.AudioBuffer) -> {
      return Future.withValue(openfl.media.Sound.fromAudioBuffer(audioBuffer));
    });

    return soundFuture;
  }
  #end

  #end

  /**
   * @return A list of asset libraries for this framework.
   */
  public function listLibraries():Array<String>
  {
    return backend.listLibraries();
  }

  /**
   * Get the absolute system file path for a given asset ID.
   * Queries both base assets and all loaded mods.
   *
   * @param id The asset ID to query.
   * @return The absolute file path to load for the asset.
   */
  public function getPath(id:String):String
  {
    return backend.getPath(id);
  }

  /**
   * Clear any internal path caches made by this asset library.
   */
  public function clearCache():Void
  {
    backend.clearCache();
    clearCaches();
  }

  /**
   * Get a list of all asset IDs of the specified type.
   * Queries from both base assets and all loaded mods.
   *
   * @param type The asset type to filter by (optional).
   * @return An array of asset IDs.
   */
  public function list(?type:PolymodAssetType):Array<String>
  {
    // Use pre-built cache when possible
    if (type == null && allFilesCache != null)
    {
      return allFilesCache.copy();
    }

    return backend.list(type);
  }

  public function listDirectly(modId:String, ?type:PolymodAssetType):Array<String>
  {
    var result:Array<String> = [];

    if (modId == '')
    {
      result = fileSystem.readDirectoryRecursive(assetPrefix);
    }
    else
    {
      var modDir = fileSystem.scanModDirectoriesForId(modId);
      if (modDir != null)
      {
        result = fileSystem.readModDirectory(modDir, true);
      }
    }

    // Filter
    return result.filter((id) -> {
      if (isAssetExcluded(id)) return false;
      if (modId != '' && isAssetExcludedForMod(modId, id)) return false;

      if (type == null) return true;

      var assetType = getAssetType(Path.extension(id));
      if (assetType != type) return false;
      return true;
    });
  }

  public function listModFiles(?type:PolymodAssetType):Array<String>
  {
    // Use pre-built cache
    if (allFilesCache != null)
    {
      if (type == null)
      {
        return allFilesCache.copy();
      }

      var filtered:Array<String> = [];
      for (id in allFilesCache)
      {
        if (check(id, type))
        {
          filtered.push(id);
        }
      }
      return filtered;
    }

    var items = [];
    for (id in this.assetTypes.keys())
    {
      if (items.indexOf(id) != -1) continue;
      if (Util.isMergeOrAppend(id)) continue;
      if (type == null || type == BYTES || check(id, type))
      {
        items.push(id);
      }
    }
    return items;
  }

  /**
   * Check if the given asset of the given type exists in the file system.
   * Queries only loaded mods and excludes base game assets. For some reason.
   * (If using multiple mods, it will return true if ANY of the mod folders contains this file)
   *
   * @param id The asset ID to check.
   * @param type An asset type to filter by (optional).
   * @return Whether the given asset of the given type exists in the file system.
   */
  public static inline final SCOPE_MARK:String = '@@';

  public static function scoped(id:String, modId:String):String
  {
    if (id == null || modId == null || modId.length == 0 || id.indexOf(SCOPE_MARK) >= 0) return id;
    var colon:Int = id.indexOf(':');
    var prefix:String = '';
    var rest:String = id;
    if (colon > 0 && colon < 16 && id.indexOf('/') > colon)
    {
      prefix = id.substr(0, colon + 1);
      rest = id.substr(colon + 1);
    }
    var parts:Array<String> = rest.split('/');
    var insertAt:Int = parts.length > 2 && (parts[0] == 'assets' || parts[0] == 'mods') ? 2 : (parts.length > 1 ? 1 : 0);
    parts.insert(insertAt, SCOPE_MARK + modId);
    return prefix + parts.join('/');
  }

  public static function scopeOf(id:String):Null<{modId:String, id:String}>
  {
    if (id == null) return null;
    var at:Int = id.indexOf(SCOPE_MARK);
    if (at < 0) return null;
    if (at > 0 && id.charAt(at - 1) != '/' && id.charAt(at - 1) != ':') return null;
    var end:Int = id.indexOf('/', at);
    if (end < 0) return null;
    var modId:String = id.substring(at + SCOPE_MARK.length, end);
    if (modId.length == 0) return null;
    return {modId: modId, id: id.substr(0, at) + id.substr(end + 1)};
  }

  public static function unscope(id:String):String
  {
    var scope = scopeOf(id);
    return scope != null ? scope.id : id;
  }

  function scopedFile(scope:{modId:String, id:String}):Null<String>
  {
    var index:Int = modIds.indexOf(scope.modId);
    if (index < 0 || index >= modDirs.length) return null;
    var stripped:String = stripAssetsPrefix(scope.id);
    return modHasFile(modDirs[index], stripped) ? Util.pathJoin(modDirs[index], stripped) : null;
  }

  public function check(id:String, ?type:PolymodAssetType):Bool
  {
    var scope = scopeOf(id);
    if (scope != null)
    {
      if (scopedFile(scope) != null) return true;
      return check(scope.id, type);
    }
    var exists = checkExists(id);
    if (exists && type != null && type != PolymodAssetType.BYTES)
    {
      var otherType = this.assetTypes.get(id);
      exists = (otherType == type || otherType == PolymodAssetType.BYTES || otherType == null || otherType == '');
    }
    return exists;
  }

  /**
   * Get the asset type of the asset with the given ID.
   *
   * @param id The asset ID to check.
   * @return The asset type, or `UNKNOWN` if the file couldn't be located.
   */
  public function getType(id:String):PolymodAssetType
  {
    id = unscope(id);
    var exists = checkExists(id);
    if (exists)
    {
      return this.assetTypes.get(id);
    }
    return UNKNOWN;
  }

  /**
   * Check the file system directly for an asset of the given ID.
   *
   * @param id The ID to check.
   * @param modId The mod ID to check in.
   * @return Whether the asset exists.
   */
  public function checkDirectly(id:String, modId:String = ''):Bool
  {
    id = unscope(id);
    var idStripped = stripAssetsPrefix(id);
    if (modId == null || modId == '')
    {
      return cachedFileSystemExists(idStripped);
    }
    else
    {
      if (isAssetExcludedForMod(modId, idStripped)) return false;
      return fileSystem.existsByModId(idStripped, modId);
    }
  }

  /**
   * The mod ID of the mod that contains the given asset ID.
   */
  public function modIdOf(id:String):Null<String>
  {
    var scope = scopeOf(id);
    if (scope != null)
    {
      if (scopedFile(scope) != null) return scope.modId;
      id = scope.id;
    }
    var colon:Int = id.indexOf(':');
    if (colon > 0) id = id.substr(colon + 1);
    var idStripped = stripAssetsPrefix(id);

    var f:Int = focusDirs.length;
    while (f-- > 0)
    {
      var index:Int = modDirs.indexOf(focusDirs[f]);
      if (index >= 0 && index < modIds.length && modHasFile(focusDirs[f], idStripped)) return modIds[index];
    }

    var redirected:Null<String> = redirectOf(idStripped);
    if (redirected != null) idStripped = redirected;

    var i:Int = modDirs.length;
    while (i-- > 0)
    {
      if (i >= modIds.length) continue;
      if (modHasFile(modDirs[i], idStripped)) return modIds[i];
      if (hasOverlays() && variantPath(modDirs[i], idStripped) != null) return modIds[i];
    }
    return null;
  }

  /**
   * Like `file`, but gives back the file that the system can open when the mod keeps it somewhere else.
   */
  public function diskFile(id:String):String
  {
    var path:String = file(id);
    return fileSystem.diskPath(path) ?? path;
  }

  /**
   * Get the absolute file path of the given asset id.
   * Queries both base assets and all loaded mods.
   *
   * @param id The ID of the asset to query.
   * @param modDir A mod directory to fetch from directly. (optional)
   * @return The asset's absolute file path.
   */
  public function file(id:String, modDir:String = ''):String
  {
    var scope = scopeOf(id);
    if (scope != null)
    {
      if (modDir == '')
      {
        var path:Null<String> = scopedFile(scope);
        if (path != null) return path;
      }
      id = scope.id;
    }
    var idStripped = stripAssetsPrefix(id);
    if (modDir != '')
    {
      if (idStripped.startsWith(modDir)) return idStripped;
      return Util.pathJoin(modDir, idStripped);
    }

    var redirected:Null<String> = redirectOf(idStripped);
    if (redirected != null) return file(redirected);

    var result = '';
    var resultLocalized = false;
    for (modDir in modDirs)
    {
      #if firetongue
      if (localeAssetPrefix != null)
      {
        var localePath = Util.pathJoin(modDir, Util.pathJoin(localeAssetPrefix, idStripped));
        if (cachedFileSystemExists(localePath))
        {
          result = localePath;
          resultLocalized = true;
        }
      }
      // Else, FireTongue not enabled.
      #end

      if (resultLocalized) continue;

      if (!resultLocalized)
      {
        // If we have an asset prefix

        var filePath = Util.pathJoin(modDir, idStripped);
        var variant:Null<String> = hasOverlays() ? variantPath(modDir, idStripped) : null;
        if (variant != null) result = variant;
        else if (modHasFile(modDir, idStripped)) result = filePath;
      }
    }
    if (!resultLocalized)
    {
      for (focusDir in focusDirs)
      {
        var focusPath = Util.pathJoin(focusDir, idStripped);
        var focusVariant:Null<String> = hasOverlays() ? variantPath(focusDir, idStripped) : null;
        if (focusVariant != null) result = focusVariant;
        else if (modHasFile(focusDir, idStripped)) result = focusPath;
      }
    }
    return result;
  }

  /**
   * Get the filename of the given asset id, with the given locale prefix prepended.
   * This ignores installed mods.
   *
   * @param id The asset ID.
   * @return The localized filename path, or `null` if FireTongue localization is not enabled.
   */
  public function fileLocale(id:String):Null<String>
  {
    id = unscope(id);
    #if firetongue
    if (localeAssetPrefix != null)
    {
      var idStripped = stripAssetsPrefix(id);
      return Util.pathJoin(localeAssetPrefix, idStripped);
    }
    // Else, Firetongue is not enabled.
    #end
    // Else, Firetongue is not installed.
    return null;
  }

  public function indexOf(modDir:String):Null<ModFileIndex>
  {
    if (!PolymodConfig.fileIndex) return null;
    final known:Null<ModFileIndex> = fileIndexes.get(modDir);
    if (known != null || !modDirs.contains(modDir)) return known;
    try
    {
      buildFileIndex(modDir, fileSystem.readDirectoryRecursive(modDir) ?? []);
    }
    catch (e:Dynamic)
    {
      return null;
    }
    return fileIndexes.get(modDir);
  }

  public function modHasFile(modDir:String, stripped:String):Bool
  {
    if (ignoresFiles && isAssetExcludedForMod(resolveModIdForDir(modDir), stripped)) return false;
    final index:Null<ModFileIndex> = isPlainPath(stripped) ? indexOf(modDir) : null;
    return index != null ? index.exists(stripped) : cachedFileSystemExists(Util.pathJoin(modDir, stripped));
  }

  static function isPlainPath(path:String):Bool
  {
    if (path.length == 0) return false;
    final first:Null<Int> = path.charCodeAt(0);
    if (first == '/'.code || first == '.'.code) return false;
    if (first == '_'.code && path.startsWith('_polymod')) return false;
    return path.indexOf('\\') < 0 && path.indexOf('//') < 0 && path.indexOf('/.') < 0 && path.charCodeAt(path.length - 1) != '/'.code;
  }

  function buildFileIndex(modDir:String, files:Array<String>):Void
  {
    if (!PolymodConfig.fileIndex) return;
    final index:ModFileIndex = new ModFileIndex(modDir, files, ignoresCase());
    final next:Map<String, ModFileIndex> = fileIndexes.copy();
    next.set(modDir, index);
    fileIndexes = next;
    indexVariants(index);
  }

  function indexVariants(index:ModFileIndex):Void
  {
    final found:Array<String> = [];
    if (index.isFolder(PolymodConfig.variantRoot))
    {
      for (file in index.list(PolymodConfig.variantRoot))
      {
        final rest:String = file.substr(PolymodConfig.variantRoot.length + 1);
        final slash:Int = rest.indexOf('/');
        if (slash <= 0) continue;
        final name:String = rest.substr(0, slash).toLowerCase();
        if (!found.contains(name)) found.push(name);
      }
    }
    final next:Map<String, Array<String>> = modVariants.copy();
    next.set(index.root, found);
    modVariants = next;
  }

  function ignoresCase():Bool
  {
    #if sys
    var inner:IFileSystem = fileSystem;
    while (true)
    {
      if (Std.isOfType(inner, polymod.fs.CachedFileSystem)) inner = (cast inner : polymod.fs.CachedFileSystem).inner;
      else if (Std.isOfType(inner, polymod.fs.LayeredFileSystem)) inner = (cast inner : polymod.fs.LayeredFileSystem).inner;
      else
        break;
    }
    return Std.isOfType(inner, polymod.fs.SysFileSystem);
    #else
    return false;
    #end
  }

  function cachedFileSystemExists(path:String):Bool
  {
    if (fileExistsCache.exists(path))
    {
      return fileExistsCache.get(path);
    }

    var exists = fileSystem.exists(path);
    fileExistsCache.set(path, exists);
    return exists;
  }

  function checkExists(id:String):Bool
  {
    return hasInMods(id) && !isAssetExcluded(id);
  }

  function hasInMods(id:String):Bool
  {
    id = stripAssetsPrefix(id);
    var redirected:Null<String> = redirectOf(id);
    if (redirected != null) return checkExists(redirected);
    for (modDir in modDirs)
    {
      if (hasOverlays() && variantPath(modDir, id) != null) return true;
      #if firetongue
      if (localeAssetPrefix != null)
      {
        var localePath = Util.pathJoin(modDir, Util.pathJoin(localeAssetPrefix, id));
        if (cachedFileSystemExists(localePath)) return true;
      }
      // Else, FireTongue not enabled.
      #end

      if (modHasFile(modDir, id)) return true;
    }
    // The loop didn't find it.
    return false;
  }

  function init():Void
  {
    redirects = [];
    folderRedirects = [];
    redirectCount = 0;
    conditionalFolders = [];
    replacements.clear();
    assetTypes = [];
    typeLibraries = ['default' => []];

    // Load libraries from frameworkParams.
    if (frameworkParams != null && frameworkParams.assetLibraryPaths != null)
    {
      for (k in frameworkParams.assetLibraryPaths.keys())
      {
        if (!typeLibraries.exists(k)) typeLibraries.set(k, []);
      }
    }

    initExtensions();
    if (parseRules == null) parseRules = ParseRules.getDefault();
    if (modDirs != null)
    {
      for (modDir in modDirs)
      {
        initMod(modDir);
      }
    }
  }

  function buildAllFilesCache():Void
  {
    allFilesCache = [];
    for (id in assetTypes.keys())
    {
      if (Util.isMergeOrAppend(id)) continue;
      allFilesCache.push(id);
    }
  }

  function initExtensions():Void
  {
    if (extensions == null) extensions = new Map<String, PolymodAssetType>();

    extensionSet('mp3', AUDIO_SOUND);
    extensionSet('ogg', AUDIO_SOUND);
    extensionSet('wav', AUDIO_SOUND);

    extensionSet('otf', FONT);
    extensionSet('ttf', FONT);

    extensionSet('bmp', IMAGE);
    extensionSet('gif', IMAGE);
    extensionSet('jpg', IMAGE);
    extensionSet('png', IMAGE);
    extensionSet('tga', IMAGE);
    extensionSet('tif', IMAGE);
    extensionSet('tiff', IMAGE);

    extensionSet('csv', TEXT);
    extensionSet('hx', TEXT);
    extensionSet('hxc', TEXT);
    extensionSet('hxs', TEXT);
    extensionSet('json', TEXT);
    extensionSet('md', TEXT);
    extensionSet('mpf', TEXT);
    extensionSet('tmx', TEXT);
    extensionSet('tsv', TEXT);
    extensionSet('tsx', TEXT);
    extensionSet('txt', TEXT);
    extensionSet('vdf', TEXT);
    extensionSet('xml', TEXT);

    extensionSet('cppia', BYTES);

    extensionSet('avi', VIDEO);
    extensionSet('mkv', VIDEO);
    extensionSet('mov', VIDEO);
    extensionSet('mp4', VIDEO);
    extensionSet('webm', VIDEO);
  }

  function extensionSet(str:String, type:PolymodAssetType):Void
  {
    if (!extensions.exists(str))
    {
      extensions.set(str, type);
    }
  }

  function initMod(modDir:String):Void
  {
    if (modDir == null) return;
    Polymod.info(MOD_LOAD_START, 'Preparing to load mod $modDir');

    var all:Array<String> = null;

    if (dirCache.exists(modDir))
    {
      all = dirCache.get(modDir);
    }
    else
    {
      try
      {
        if (cachedFileSystemExists(modDir))
        {
          all = fileSystem.readDirectoryRecursive(modDir);
          dirCache.set(modDir, all);
        }
      }
      catch (msg:Dynamic)
      {
        Polymod.error(MOD_LOAD_FAILED, 'Failed to load mod $modDir : $msg', INIT);
        throw('ModAssetLibrary._initMod("$modDir") failed: $msg');
      }
    }

    all ??= [];

    if (ignoresFiles) all = all.filter(file -> !isAssetExcludedForMod(resolveModIdForDir(modDir), file));
    buildFileIndex(modDir, all);
    loadRedirects(modDir);
    loadConditions(modDir, all);

    for (file in all)
    {
      if (file == PolymodConfig.redirectFile || file == PolymodConfig.settingsFile || file == PolymodConfig.conditionsFile) continue;
      var conditional = conditionalFolderOf(modDir, file);
      if (conditional != null)
      {
        conditional.files.push(file.substr(conditional.folder.length + 1));
        continue;
      }
      if (file.startsWith(PolymodConfig.replaceFolder + '/'))
      {
        if (!isAssetExcluded(file))
        {
          if (!replacements.exists(modDir)) replacements.set(modDir, []);
          replacements.get(modDir).push(file);
        }
        continue;
      }
      var variant = variantOf(file);
      if (variant != null)
      {
        if (PolymodConfig.variants.contains(variant.variant) && !assetTypes.exists(variant.id))
        {
          assetTypes.set(variant.id, getAssetType(Path.extension(variant.id).toLowerCase()));
          typeLibraries.get('default').push(variant.id);
        }
        continue;
      }
      var ext:String = Path.extension(file).toLowerCase();
      var assetType = getAssetType(ext);
      assetTypes.set(file, assetType);

      var kruePath:String = file;
      for (folder in [PolymodConfig.mergeFolder, PolymodConfig.appendFolder])
      {
        if (Util.uIndexOf(file, '$folder/') == 0)
        {
          kruePath = Util.uSubstring(file, folder.length + 1);
          break;
        }
      }
      var libi = Util.uIndexOf(kruePath, '/');
      var lib:String = libi != -1 ? Util.uSubstring(kruePath, 0, libi) : '';
      if (lib != '')
      {
        var added = false;
        if (frameworkParams != null && frameworkParams.assetLibraryPaths != null)
        {
          for (k in frameworkParams.assetLibraryPaths.keys())
          {
            var v = frameworkParams.assetLibraryPaths.get(k);
            if (v == lib)
            {
              if (!typeLibraries.exists(k)) typeLibraries.set(k, []);
              typeLibraries.get(k).push(file);
              added = true;
              break;
            }
          }
        }
        if (!added) typeLibraries.get('default').push(file);
      }
      else
      {
        typeLibraries.get('default').push(file);
      }

      #if (openfl && !nme)
      if (assetType == FONT)
      {
        var font = Font.fromFile(this.file(file, modDir));

        if (font == null)
        {
          font = Font.fromBytes(fileSystem.getFileBytes(this.file(file, modDir)));
        }

        if (font != null)
        {
          // Check if font is already registered before registering
          @:privateAccess
          if (!Font.__fontByName.exists(font.fontName))
          {
            Font.registerFont(font);
          }
        }
      }
      #end
    }
    Polymod.info(MOD_LOAD_DONE, 'Done loading mod $modDir');
  }

  @:allow(polymod.backends.LimeCoreLibrary)
  function initRedirectPath(libraryId:String, redirectPath:String, pathPrefix:String = ''):Array<String>
  {
    if (!typeLibraries.exists(libraryId))
    {
      typeLibraries.set(libraryId, []);
    }

    if (redirectPath == null || redirectPath == '') return [];

    redirectPath = Util.pathJoin(redirectPath, pathPrefix);

    if (!cachedFileSystemExists(redirectPath))
    {
      Polymod.error(ASSET_REDIRECT_MISSING_DIRECTORY, 'Failed to load core asset redirect $redirectPath : Directory does not exist!', INIT);
      return [];
    }

    var all:Array<String> = [];

    try
    {
      all = fileSystem.readDirectoryRecursive(redirectPath);
    }
    catch (msg:Dynamic)
    {
      Polymod.error(ASSET_REDIRECT_FAILED, 'Failed to load core asset redirect $redirectPath : $msg', INIT);
      return [];
    }

    for (f in all)
    {
      var ext:String = Path.extension(f).toLowerCase();
      var assetType = getAssetType(ext);
      assetTypes.set(f, assetType);
      if (!typeLibraries.exists(libraryId)) typeLibraries.set(libraryId, []);
      typeLibraries.get(libraryId).push(f);
      #if (openfl && !nme)
      if (assetType == FONT)
      {
        var font = Font.fromFile(file(f, redirectPath));

        if (font == null)
        {
          font = Font.fromBytes(fileSystem.getFileBytes(file(f, redirectPath)));
        }

        if (font != null)
        {
          @:privateAccess
          if (!Font.__fontByName.exists(font.fontName))
          {
            Font.registerFont(font);
          }
        }
      }
      #end
    }
    var keyCount = typeLibraries.get(libraryId).length;
    Polymod.info(ASSET_REDIRECT_DONE, 'Done loading core asset redirect $redirectPath ($keyCount keys)', INIT);

    buildAllFilesCache();

    return all;
  }

  /**
   * Strip the `assets/` prefix from a file path, if it is present.
   * If your app uses a different asset path prefix, you can override this with the `assetPrefix` parameter.
   *
   * @param id The path to strip.
   * @return The modified path
   */
  public function stripAssetsPrefix(id:String):String
  {
    if (id.startsWith(assetPrefix))
    {
      return Util.uSubstr(id, assetPrefix.length);
    }
    return id;
  }

  /**
   * Add the `assets/` prefix to a file path, if it isn't present.
   * If your app uses a different asset path prefix, you can override this with the `assetPrefix` parameter.
   *
   * @param id The path to prepend
   * @return The modified path
   */
  public function prependAssetsPrefix(id:String):String
  {
    if (id.startsWith(assetPrefix))
    {
      return id;
    }
    return '$assetPrefix$id';
  }

  public function isAssetExcluded(id:String):Bool
  {
    if (ignoredFiles.length == 0) return false;
    if (ignoredFilesCache.exists(id)) return ignoredFilesCache.get(id);

    var idStripped = stripAssetsPrefix(id);
    var idPrepend = prependAssetsPrefix(idStripped);

    for (pattern in ignoredFiles)
    {
      if (Util.uIndexOf(idStripped, pattern) == 0 || Util.uIndexOf(idPrepend, pattern) == 0 || Util.uIndexOf(idStripped, '/$pattern') != -1)
      {
        ignoredFilesCache.set(id, true);
        return true;
      }
    }

    ignoredFilesCache.set(id, false);
    return false;
  }

  function resolveModIdForDir(modDir:String):Null<String>
  {
    if (modDir == null || modDirs == null || modIds == null) return null;

    var idx = modDirs.indexOf(modDir);
    if (idx != -1 && idx < modIds.length) return modIds[idx];

    return null;
  }

  function normalizeIgnorePath(path:String):String
  {
    var p = path.replace("\\", "/");
    while (p.startsWith("./"))
      p = p.substr(2);
    if (p.startsWith(assetPrefix)) p = p.substr(assetPrefix.length);
    return p;
  }

  function matchesIgnorePattern(relPath:String, patterns:Array<String>):Bool
  {
    if (patterns == null || patterns.length == 0) return false;
    var p = normalizeIgnorePath(relPath);

    for (raw in patterns)
    {
      if (raw == null) continue;
      var pat = normalizeIgnorePath(raw.trim());
      if (pat == "") continue;

      if (pat.endsWith("/"))
      {
        if (p.startsWith(pat) || p.indexOf("/" + pat) != -1) return true;
      }
      else if (p == pat || p.startsWith(pat + "/") || p.endsWith("/" + pat))
      {
        return true;
      }
    }
    return false;
  }

  public function isAssetExcludedForMod(modId:String, id:String):Bool
  {
    if (modId == null) return false;
    var patterns = modIgnoreById.get(modId);
    if (patterns == null || patterns.length == 0) return false;

    var key = modId + ":" + id;
    if (modIgnoredCache.exists(key)) return modIgnoredCache.get(key);

    var excluded = matchesIgnorePattern(id, patterns);
    modIgnoredCache.set(key, excluded);
    return excluded;
  }

  public function destroy():Void
  {
    backend?.destroy();
    clearCaches();
    Polymod.clearScripts();
  }
}


typedef ConditionalFolder =
{
  var folder:String;
  var condition:Dynamic;
  var files:Array<String>;
}

typedef PolymodAssetLibraryParams =
{
  /**
   * the Haxe framework you're using (OpenFL, HEAPS, Kha, NME, etc..)
   * If not specified, it will be auto-detected.
   */
  ?framework:PolymodFramework,

  /**
   * the file system to use to access mod assets from storage
   */
  fileSystem:IFileSystem,

  /**
   * (optional) any specific settings for your particular Framework
   */
  ?frameworkParams:FrameworkParams,

  /**
   * (optional) your own custom backend for handling assets
   */
  ?customBackend:Class<IBackend>,

  /**
   * IDs of the mods to load.
   * order matters -- mod files will load from first to last, with last taking precedence
   */
  modIds:Array<String>,

  /**
   * paths to each mod's root directories.
   * order matters -- mods will load from first to last, with last taking precedence
   */
  modDirs:Array<String>,

  /**
   * (optional) formatting rules for parsing various data formats
   */
  ?parseRules:ParseRules,

  /**
   * (optional) list of files it ignore in this mod asset library (get the fallback version instead)
   */
  ?ignoredFiles:Array<String>,

  /**
   * (optional) per-mod ignore lists keyed by mod ID to exclude files or folders from that mod.
   */
  ?modIgnoreById:Map<String, Array<String>>,

  /**
   * (optional) maps file extensions to asset types. This ensures e.g. text files with unfamiliar extensions are handled properly.
   */
  ?extensionMap:Map<String, PolymodAssetType>,

  /**
   * (optional) if your assets folder is not named `assets/`, you can specify the proper name here
   * This prevents some bugs when calling `Assets.list()`, among other things.
   */
  ?assetPrefix:String,

  #if firetongue
  /**
   * (optional) a FireTongue instance for Polymod to hook into for localization support
   */
  ?firetongue:FireTongue,
  #end

  /**
   * (optional) whether to parse and allow for initialization of classes in script files
   */
  ?useScriptedClasses:Bool,
}
