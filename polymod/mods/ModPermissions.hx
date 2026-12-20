package polymod.mods;

import haxe.Json;
import polymod.Polymod.ModMetadata;

using StringTools;

enum abstract ModPermissionState(String) from String to String
{
  var GRANTED = 'granted';
  var DENIED = 'denied';
  var UNDECIDED = 'undecided';
}

typedef ModPermissionInfo =
{
  id:String,
  title:String,
  description:String,
  risky:Bool
}

class ModPermissions
{
  public static var file:String = 'mod-permissions.json';

  public static var grantSafeByDefault:Bool = true;

  public static var onDecision:Null<(modId:String, permission:String, state:ModPermissionState) -> Void> = null;

  public static final KNOWN:Map<String, ModPermissionInfo> = [
    'network' => {id: 'network', title: 'Internet', description: 'Download and send data over the internet', risky: true},
    'files' => {id: 'files', title: 'Files', description: 'Read and write files outside its own folder', risky: true},
    'process' => {id: 'process', title: 'Programs', description: 'Start other programs on this device', risky: true},
    'clipboard' => {id: 'clipboard', title: 'Clipboard', description: 'Read and change the clipboard', risky: true},
    'save' => {id: 'save', title: 'Save data', description: 'Read and change your save data', risky: true},
    'storage' => {id: 'storage', title: 'Mod data', description: 'Keep its own settings and data', risky: false},
    'window' => {id: 'window', title: 'Window', description: 'Move, resize or rename the game window', risky: false},
    'discord' => {id: 'discord', title: 'Discord', description: 'Change your Discord status', risky: false},
    'haptics' => {id: 'haptics', title: 'Vibration', description: 'Make the device vibrate', risky: false}
  ];

  static var decisions:Null<Map<String, Map<String, ModPermissionState>>> = null;

  /**
   * Make scripts follow the permissions: a script from a mod that may not use a permission gets an error
   * when it touches a class or field guarded by it, and `onBlocked` is called so the game can ask the player.
   * Scripts that don't come from a mod (the game's own assets) are never limited.
   */
  public static var enforce(default, set):Bool = false;

  /**
   * Called when a script was stopped, with the mod, the permission it needs and what it tried to use.
   * Grant the permission and the next try works.
   */
  public static var onBlocked:Null<(modId:String, permission:String, target:String) -> Void> = null;

  /**
   * Class names, package prefixes (ending in `.`) and `Class.field` names guarded by each permission.
   */
  public static final guards:Map<String, String> = [
    'sys.io.File' => 'files',
    'sys.FileSystem' => 'files',
    'sys.io.FileInput' => 'files',
    'sys.io.FileOutput' => 'files',
    'Sys.setCwd' => 'files',
    'sys.io.Process' => 'process',
    'Sys.command' => 'process',
    'Sys.putEnv' => 'process',
    'sys.net.' => 'network',
    'sys.ssl.' => 'network',
    'haxe.Http' => 'network',
    'haxe.http.' => 'network',
    'openfl.net.' => 'network',
    'lime.net.' => 'network',
    'lime.system.Clipboard' => 'clipboard',
    'openfl.desktop.Clipboard' => 'clipboard'
  ];

  static var classGuardCache:Map<String, String> = new Map();
  static var fieldGuards:Null<Map<String, Map<String, String>>> = null;

  /**
   * Guards `target` (a class name, a package prefix ending in `.`, or `Class.field`) with `permission`.
   */
  public static function guard(target:String, permission:String):Void
  {
    guards.set(target, permission.toLowerCase());
    resetGuards();
  }

  public static function unguard(target:String):Void
  {
    guards.remove(target);
    resetGuards();
  }

  /**
   * The permission needed to use `className`, or `className.field` when `field` is given, or null.
   */
  public static function permissionFor(className:String, ?field:String):Null<String>
  {
    if (className == null) return null;
    if (field != null)
    {
      if (fieldGuards == null) buildFieldGuards();
      final byField = fieldGuards.get(className);
      if (byField != null)
      {
        final permission:Null<String> = byField.get(field);
        if (permission != null) return permission;
      }
    }
    final cached:Null<String> = classGuardCache.get(className);
    if (cached != null) return cached.length > 0 ? cached : null;
    var best:String = '';
    var bestLength:Int = -1;
    for (target => permission in guards)
    {
      final matches:Bool = target.endsWith('.') ? className.startsWith(target) : className == target;
      if (matches && target.length > bestLength)
      {
        best = permission;
        bestLength = target.length;
      }
    }
    classGuardCache.set(className, best);
    return best.length > 0 ? best : null;
  }

  /**
   * Whether a script of `modId` may use `className` (or one of its fields). Calls `onBlocked` when it may not.
   */
  public static function check(modId:Null<String>, className:String, ?field:String):Bool
  {
    if (!enforce || modId == null) return true;
    final permission:Null<String> = permissionFor(className, field);
    if (permission == null || allowedById(modId, permission)) return true;
    if (onBlocked != null) onBlocked(modId, permission, field != null ? '$className.$field' : className);
    return false;
  }

  static function buildFieldGuards():Void
  {
    fieldGuards = new Map();
    for (target => permission in guards)
    {
      if (target.endsWith('.')) continue;
      final dot:Int = target.lastIndexOf('.');
      if (dot <= 0) continue;
      final owner:String = target.substr(0, dot);
      final field:String = target.substr(dot + 1);
      if (field.length == 0 || field.charCodeAt(0) < 'a'.code || field.charCodeAt(0) > 'z'.code) continue;
      var byField = fieldGuards.get(owner);
      if (byField == null)
      {
        byField = new Map();
        fieldGuards.set(owner, byField);
      }
      byField.set(field, permission);
    }
  }

  static function resetGuards():Void
  {
    classGuardCache = new Map();
    fieldGuards = null;
    changed();
  }

  static function changed():Void
  {
    polymod.hscript._internal.PolymodScriptClass.bumpBlacklistGeneration();
  }

  static function set_enforce(value:Bool):Bool
  {
    enforce = value;
    changed();
    return value;
  }

  public static function info(permission:String):ModPermissionInfo
  {
    final id:String = permission.toLowerCase();
    final known:Null<ModPermissionInfo> = KNOWN.get(id);
    return known ?? {id: id, title: id, description: 'A permission this game does not know', risky: true};
  }

  public static function requested(mod:ModMetadata):Array<String>
  {
    return mod == null || mod.permissions == null ? [] : mod.permissions.copy();
  }

  public static function state(modId:String, permission:String):ModPermissionState
  {
    final perms = load().get(modId);
    final id:String = permission.toLowerCase();
    if (perms != null && perms.exists(id)) return perms.get(id);
    return UNDECIDED;
  }

  /**
   * Whether the mod may do this now. A mod that did not ask for a permission never has it,
   * and safe permissions it asked for are allowed until the player denies them when `grantSafeByDefault` is set.
   */
  public static function allowed(mod:ModMetadata, permission:String):Bool
  {
    if (mod == null) return false;
    final id:String = permission.toLowerCase();
    if (!requested(mod).contains(id)) return false;
    return switch (state(mod.id, id))
    {
      case GRANTED: true;
      case DENIED: false;
      default: grantSafeByDefault && !info(id).risky;
    }
  }

  public static function allowedById(modId:String, permission:String):Bool
  {
    final mod:Null<ModMetadata> = findMod(modId);
    return mod != null && allowed(mod, permission);
  }

  /**
   * Risky permissions the mod asks for that the player has not answered yet.
   */
  public static function pending(mod:ModMetadata):Array<String>
  {
    return [for (id in requested(mod)) if (state(mod.id, id) == UNDECIDED && info(id).risky) id];
  }

  public static function grant(modId:String, permission:String):Void
  {
    decide(modId, permission, GRANTED);
  }

  public static function deny(modId:String, permission:String):Void
  {
    decide(modId, permission, DENIED);
  }

  public static function grantAll(mod:ModMetadata):Void
  {
    for (id in requested(mod))
      decide(mod.id, id, GRANTED, false);
    save();
  }

  public static function revoke(modId:String, ?permission:String):Void
  {
    final all = load();
    if (permission == null) all.remove(modId);
    else
      all.get(modId)?.remove(permission.toLowerCase());
    save();
  }

  public static function summary(mod:ModMetadata):Array<{permission:ModPermissionInfo, state:ModPermissionState, allowed:Bool}>
  {
    return [
      for (id in requested(mod))
        {permission: info(id), state: state(mod.id, id), allowed: allowed(mod, id)}
    ];
  }

  public static function require(mod:ModMetadata, permission:String):Void
  {
    if (!allowed(mod, permission)) throw 'The mod ${mod?.id ?? "?"} is not allowed to use "${permission}"';
  }

  public static function reload():Void
  {
    decisions = null;
    load();
  }

  static function decide(modId:String, permission:String, value:ModPermissionState, write:Bool = true):Void
  {
    final all = load();
    var perms = all.get(modId);
    if (perms == null)
    {
      perms = [];
      all.set(modId, perms);
    }
    final id:String = permission.toLowerCase();
    perms.set(id, value);
    if (write) save();
    changed();
    if (onDecision != null) onDecision(modId, id, value);
  }

  static function findMod(modId:String):Null<ModMetadata>
  {
    try
    {
      return Polymod.getModMetadata(modId);
    }
    catch (_:Dynamic)
    {
      return null;
    }
  }

  static function load():Map<String, Map<String, ModPermissionState>>
  {
    if (decisions != null) return decisions;
    final result:Map<String, Map<String, ModPermissionState>> = [];
    #if sys
    try
    {
      if (sys.FileSystem.exists(file))
      {
        final data:Dynamic = Json.parse(sys.io.File.getContent(file));
        for (modId in Reflect.fields(data))
        {
          final entry:Dynamic = Reflect.field(data, modId);
          final perms:Map<String, ModPermissionState> = [];
          for (id in Reflect.fields(entry))
            perms.set(id, Std.string(Reflect.field(entry, id)));
          result.set(modId, perms);
        }
      }
    }
    catch (_:Dynamic) {}
    #end
    decisions = result;
    return result;
  }

  static function save():Void
  {
    #if sys
    final data:Dynamic = {};
    for (modId => perms in load())
    {
      final entry:Dynamic = {};
      for (id => value in perms)
        Reflect.setField(entry, id, (value : String));
      Reflect.setField(data, modId, entry);
    }
    try
    {
      final folder:String = haxe.io.Path.directory(file);
      if (folder.length > 0 && !sys.FileSystem.exists(folder)) sys.FileSystem.createDirectory(folder);
      final temp:String = file + '.tmp';
      sys.io.File.saveContent(temp, Json.stringify(data, null, '  '));
      if (sys.FileSystem.exists(file)) sys.FileSystem.deleteFile(file);
      sys.FileSystem.rename(temp, file);
    }
    catch (_:Dynamic) {}
    #end
  }
}
