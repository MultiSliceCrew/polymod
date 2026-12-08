package polymod.mods;

import haxe.Json;
import polymod.Polymod.ModMetadata;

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
