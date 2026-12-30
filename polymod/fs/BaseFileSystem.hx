package polymod.fs;

import haxe.io.Bytes;
import polymod.Polymod.ModMetadata;
import polymod.Polymod.PolymodErrorOrigin;
import polymod.fs.PolymodFileSystem.IFileSystem;
import polymod.fs.PolymodFileSystem.PolymodFileSystemParams;
import polymod.mods.ModManifest;
import polymod.mods.ModProblems;
import polymod.util.Util;
import polymod.util.VersionUtil;
import thx.semver.VersionRule;

#if lime
import lime.app.Future;
#end

/**
 * Abstract base class providing partial file system implementations.
 * Extend this and override methods as needed.
 */
abstract class BaseFileSystem implements IFileSystem
{
  /**
   * The directory relative to the application path where mods are located.
   */
  public final modRoot:String;

  /**
   * A cache of the directories containing mod metadata, indexed by mod ID.
   */
  var modMetadataLocations:Map<String, String> = [];

  public function new(params:PolymodFileSystemParams)
  {
    this.modRoot = params.modRoot;
  }

  /**
   * Called when Polymod commands that a mod with the given ID is loaded.
   * @param id The ID of the mod that was loaded.
   */
  public function onLoadMod(id:String):Void {}

  /**
   * Called when Polymod commands that a mod with the given ID is unloaded.
   * @param id The ID of the mod that was unloaded.
   */
  public function onUnloadMod(id:String):Void {}

  /**
   * Return whether the file or directory exists in a specific mod.
   *
   * @param path The path to check.
   * @param modId A specific mod ID to check within.
   * @return Whether the file or directory exists in that mod.
   */
  public function existsByModId(path:String, modId:String):Bool
  {
    var modDir:String = scanModDirectoriesForId(modId) ?? return false;
    var relativeDir:String = Util.pathJoin(modRoot, modDir);

    return exists(Util.pathJoin(relativeDir, path));
  }

  /**
   * Returns a list of files contained within the provided mod directory path.
   *
   * @param modDir The mod path to check.
   * @param recursive Whether to check all subfolder recursively. Returns only files.
   * @return An array of file paths.
   */
  public function readModDirectory(modDir:String, recursive:Bool = true):Array<String>
  {
    return recursive ? readDirectoryRecursive(Util.pathJoin(modRoot, modDir)) : readDirectory(Util.pathJoin(modRoot, modDir));
  }

  /**
   * Returns the content of a given file as a string.
   *
   * @param path The file to read.
   * @return The text content of the file, or `null` if the file can't be found.
   */
  public function getFileContent(path:String):Null<String>
  {
    return getFileBytes(path)?.toString();
  }

  /**
   * Where a file is on the disk, for the parts of a game that open files by themselves, such as videos and fonts.
   *
   * @param path The path of the file.
   * @return A path that the system can open, or `null` when the file is not on the disk by itself.
   */
  public function diskPath(path:String):Null<String>
  {
    return null;
  }

  #if lime
  /**
   * Load the byte data for a file asynchronously.
   *
   * @param path The path to retrieve byte data from.
   * @return A future which returns the file bytes.
   */
  public function loadFileBytes(path:String):Future<Bytes>
  {
    var performWork:Void->Bytes = () -> {
      var result = getFileBytes(path);
      if (result == null)
      {
        throw 'Could not load file bytes $path';
      }
      return result;
    };

    return new Future(performWork, true);
  }

  /**
   * Load the byte data for a file from a specific mod, asynchronously.
   *
   * @param path The path to retrieve byte data from, relative to the asset root.
   * @param modId A specific mod ID to retrieve an asset from.
   * @return A future which returns the file bytes.
   */
  public function loadFileBytesByModId(path:String, modId:String):Future<Bytes>
  {
    var modDir:Null<String> = scanModDirectoriesForId(modId);
    if (modDir == null) return null;
    var relativeDir = Util.pathJoin(modRoot, modDir);

    return loadFileBytes(Util.pathJoin(relativeDir, path));
  }
  #end

  /**
   * Get the byte data for a file from a specific mod.
   *
   * @param path The path to retrieve byte data from, relative to the asset root.
   * @param modId A specific mod ID to retrieve an asset from.
   * @return The file bytes, or `null` if it couldn't be fetched.
   */
  public function getFileBytesByModId(path:String, modId:String):Null<Bytes>
  {
    var modDir:String = scanModDirectoriesForId(modId) ?? return null;
    var relativeDir:String = Util.pathJoin(modRoot, modDir);

    return getFileBytes(Util.pathJoin(relativeDir, path));
  }

  /**
   * Provide a list of valid mods for this file system to load.
   *
   * @param apiVersionRule (optional) A version query to match against the mod's API version.
   * @return An array of matching mods.
   */
  public function scanMods(?apiVersionRule:VersionRule):Array<ModMetadata>
  {
    if (apiVersionRule == null) apiVersionRule = VersionUtil.DEFAULT_VERSION_RULE;

    var result:Array<ModMetadata> = [];
    var locations:Map<String, String> = [];
    ModProblems.clear(null, DUPLICATE);

    // Read every directory on every scan, so a mod is never skipped because of a stale cached location.
    var dirsInModRoot:Array<String> = readDirectory(modRoot).copy();
    dirsInModRoot.sort(compareNames);
    for (modDir in dirsInModRoot)
    {
      if (!hasMetadataFile(modDir))
      {
        // No mod metadata there.
        continue;
      }

      var meta:Null<ModMetadata> = this.getMetadataByModDir(modDir, PolymodErrorOrigin.SCAN);
      if (meta == null)
      {
        // Unparsable mod metadata there.
        continue;
      }

      ModProblems.clear(meta.id, API_VERSION);
      if (!meta.isCompatible(apiVersionRule))
      {
        // Incompatible mod metadata there.
        ModProblems.report(meta.id, API_VERSION, 'Made for the modding version ${meta.apiVersion.toString()}, and this game uses ${apiVersionRule.toString()}.', true);
        Polymod.warning(
          MOD_API_VERSION_MISMATCH,
          'Mod "${modDir}" is not compatible with API version "${apiVersionRule.toString()}", got "${meta.apiVersion.toString()}"',
          SCAN
        );
        continue;
      }

      if (locations.exists(meta.id))
      {
        ModProblems.report(modDir, DUPLICATE, 'It has the same ID as "${locations.get(meta.id)}" ("${meta.id}"), so only one of them is used.', true);
        Polymod.warning(
          MOD_ID_DUPLICATE,
          'Mod "${modDir}" uses the id "${meta.id}" that "${locations.get(meta.id)}" already has, so it was skipped',
          SCAN
        );
        continue;
      }

      locations.set(meta.id, modDir);
      result.push(meta);
    }

    modMetadataLocations = locations;
    return result;
  }

  static function compareNames(a:String, b:String):Int
  {
    var left:String = a.toLowerCase();
    var right:String = b.toLowerCase();
    if (left < right) return -1;
    if (left > right) return 1;
    return a < b ? -1 : (a > b ? 1 : 0);
  }

  /**
   * Determines the mod directory associated with a given mod ID.
   *
   * @param modId The ID of the mod to look for.
   * @param origin The context the error occurred in (while scanning for mods, while initializing mods, etc.).
   *   Used for error reporting.
   * @return The directory path where the mod was found, or `null` if not found.
   */
  public function scanModDirectoriesForId(modId:String, ?origin:PolymodErrorOrigin):Null<String>
  {
    // Get the directory that the mod metadata is in from cache.
    var knownDirectory:Null<String> = modMetadataLocations.get(modId);
    if (knownDirectory != null) return knownDirectory;

    // Otherwise, scan all the directories in the mod root.
    for (dir in readDirectory(modRoot))
    {
      var modPath:String = Util.pathJoin(modRoot, dir);
      if (exists(modPath))
      {
        var meta:Null<ModMetadata> = null;

        var metaFile = Util.pathJoin(modPath, PolymodConfig.modMetadataFile);

        if (!exists(metaFile))
        {
          continue;
        }
        else
        {
          var metaText:Null<String> = getFileContent(metaFile);
          if (metaText == null)
          {
            Polymod.warning(MOD_MISSING_METADATA, 'Could not retrieve contents for metadata $metaFile', origin);
            continue;
          }
          meta = ModMetadata.fromJsonStr(metaText, origin);
        }

        if (meta == null) continue;

        modMetadataLocations.set(meta.id, dir);

        if (meta.id != modId && dir != modId) continue;
        meta.dirName = dir;
        meta.modPath = modPath;

        loadIcon(meta, modPath, origin);

        return dir;
      }
    }
    Polymod.error(MOD_MISSING_ID, 'Could not find mod with ID: $modId', origin);
    return null;
  }

  function loadIcon(meta:ModMetadata, modPath:String, ?origin:PolymodErrorOrigin):Void
  {
    ModProblems.clear(meta.id, ICON);
    var iconFile:Null<String> = getModIconPath(modPath, origin);
    if (iconFile == null) return;

    var iconBytes:Null<Bytes> = null;
    try
    {
      iconBytes = getFileBytes(iconFile);
    }
    catch (e:Dynamic)
    {
      Polymod.warning(MOD_MISSING_ICON, 'Could not read the mod icon $iconFile: $e', origin);
      return;
    }
    if (iconBytes == null)
    {
      Polymod.warning(MOD_MISSING_ICON, 'Could not obtain mod icon data from file: $iconFile', origin);
      return;
    }

    var problem:Null<String> = PolymodConfig.checkIcons ? polymod.util.ImageInfo.problem(iconBytes, PolymodConfig.maxIconSize) : null;
    if (problem != null)
    {
      Polymod.warning(MOD_INVALID_ICON, 'The icon $iconFile was left out: $problem', origin);
      ModProblems.report(meta.id, ICON, 'The icon can\'t be used: $problem.');
      return;
    }

    meta.icon = iconBytes;
    meta.iconPath = iconFile;
  }

  function getModIconPath(modPath:String, ?origin:PolymodErrorOrigin):Null<String>
  {
    for (iconBasePath in PolymodConfig.modIconFile)
    {
      var iconFile = Util.pathJoin(modPath, iconBasePath);

      if (!exists(iconFile)) continue;

      return iconFile;
    }

    Polymod.warning(MOD_MISSING_ICON, 'Could not find any mod icons for mod: $modPath', origin);
    return null;
  }

  /**
   * Get the metadata for a given mod.
   * This function is DEPRECATED, use `getMetadataByModDir` for the same result.
   *
   * @param dirName The directory name of the mod.
   * @param origin The error reporting origin.
   * @return The mod metadata, or `null` if not found.
   */
  @:deprecated('getMetadata is deprecated, use getMetadataByModDir')
  public function getMetadata(dirName:String, ?origin:PolymodErrorOrigin):Null<ModMetadata>
  {
    return getMetadataByModDir(dirName, origin);
  }

  /**
   * Provides the metadata for a given mod by its directory.
   *
   * @param dir The directory of the mod.
   * @param origin The context the error occurred in (while scanning for mods, while initializing mods, etc.).
   *   Used for error reporting.
   * @return The mod metadata, or `null` if the mod does not exist.
   */
  public function getMetadataByModDir(dirName:String, ?origin:PolymodErrorOrigin):Null<ModMetadata>
  {
    var modPath:String = Util.pathJoin(modRoot, dirName);
    if (exists(modPath))
    {
      var meta:Null<ModMetadata> = null;

      var metaFile:String = Util.pathJoin(modPath, PolymodConfig.modMetadataFile);

      if (!exists(metaFile) && PolymodConfig.metadataOptional && looksLikeMod(modPath))
      {
        meta = ModMetadata.generate(dirName);
      }
      else if (!exists(metaFile))
      {
        Polymod.warning(MOD_MISSING_METADATA, 'Could not find mod metadata file: $metaFile', origin);
        return null;
      }
      else
      {
        ModProblems.clear(dirName, METADATA);
        var label:String = exists(Util.pathJoin(modPath, ModManifest.file)) ? ModManifest.file : PolymodConfig.modMetadataFile;
        var metaText:Null<String> = null;
        try
        {
          metaText = getFileContent(metaFile);
        }
        catch (e:Dynamic) {}
        if (metaText == null || metaText == '')
        {
          Polymod.warning(MOD_MISSING_METADATA, 'Could not read mod metadata file for mod "$dirName"', origin);
          ModProblems.report(dirName, METADATA, metaText == null ? '$label can\'t be read.' : '$label is empty.', true);
          return null;
        }

        meta = ModMetadata.fromJsonStr(metaText, origin);
        if (meta == null)
        {
          var reason:Null<String> = polymod.format.JsonTolerant.problem(metaText);
          if (reason == null) reason = StringTools.startsWith(StringTools.trim(polymod.format.JsonTolerant.clean(metaText)), '{') ? 'one of the fields has a wrong value' : 'it has to start with { and end with }';
          ModProblems.report(dirName, METADATA, '$label is wrong, $reason.', true);
        }
      }

      if (meta == null)
      {
        return null;
      }

      meta.id = meta.id == '' ? dirName : meta.id;
      meta.dirName = dirName;
      meta.modPath = modPath;

      loadIcon(meta, modPath, origin);

      return meta;
    }
    else
    {
      Polymod.error(MOD_MISSING_DIRECTORY, 'Could not find mod directory: $modPath', origin);
    }
    return null;
  }

  /**
   * Provides the metadata for a given mod by its ID.
   *
   * @param modId The ID of the mod.
   * @param origin The context the error occurred in (while scanning for mods, while initializing mods, etc.).
   *   Used for error reporting.
   * @return The mod metadata, or `null` if the mod does not exist.
   */
  public function getMetadataByModId(modId:String, ?origin:PolymodErrorOrigin):Null<ModMetadata>
  {
    var knownDirectory:Null<String> = scanModDirectoriesForId(modId, origin);
    if (knownDirectory != null)
    {
      var result:Null<ModMetadata> = getMetadataByModDir(knownDirectory, origin);
      if (result != null)
      {
        return result;
      }
      else
      {
        modMetadataLocations.remove(modId);
      }
    }

    // We don't know where the mod is located.
    return null;
  }

  /**
   * Get the metadata for a given mod.
   * This function is DEPRECATED, use `getMetadataByModId` for the same result.
   *
   * @param modId The ID of the mod as defined in the metadata.
   * @param origin The error reporting origin.
   * @return The mod metadata, or `null` if not found.
   */
  @:deprecated('This function is DEPRECATED, use `getMetadataByModId` for the same result.')
  public function getMetadataById(modId:String, ?origin:PolymodErrorOrigin):Null<ModMetadata>
  {
    return getMetadataByModId(modId, origin);
  }

  function hasMetadataFile(dirName:String):Bool
  {
    var modPath:String = Util.pathJoin(modRoot, dirName);
    if (!isDirectory(modPath)) return false;
    var metaFile:String = Util.pathJoin(modPath, PolymodConfig.modMetadataFile);
    return exists(metaFile) || (PolymodConfig.metadataOptional && looksLikeMod(modPath));
  }

  public function looksLikeMod(modPath:String):Bool
  {
    for (folder in PolymodConfig.metadataContentFolders)
      if (isDirectory(Util.pathJoin(modPath, folder))) return true;
    for (icon in PolymodConfig.modIconFile)
      if (exists(Util.pathJoin(modPath, icon))) return true;
    return false;
  }
}
