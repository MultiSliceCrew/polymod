package polymod.mods;

import haxe.Json;
import polymod.util.Util;

enum abstract ModSettingType(String) from String to String
{
  var BOOL = 'bool';
  var NUMBER = 'number';
  var INT = 'int';
  var CHOICE = 'choice';
  var TEXT = 'text';
  var COLOR = 'color';
  var KEY = 'key';
}

typedef ModSetting =
{
  id:String,
  type:ModSettingType,
  label:String,
  description:String,
  category:String,
  defaultValue:Dynamic,
  ?min:Float,
  ?max:Float,
  ?step:Float,
  ?options:Array<String>,
  ?optionLabels:Array<String>,
  ?maxLength:Int,
  restart:Bool
}

class ModSettings
{
  public static final PREFIX:String = 'setting.';

  public static var reader:Null<(modId:String) -> Null<String>> = null;

  static final schemas:Map<String, Array<ModSetting>> = [];

  static final listeners:Array<(modId:String, id:String, value:Dynamic) -> Void> = [];

  public static function onChange(listener:(modId:String, id:String, value:Dynamic) -> Void):Void
  {
    if (!listeners.contains(listener)) listeners.push(listener);
  }

  public static function offChange(listener:(modId:String, id:String, value:Dynamic) -> Void):Void
  {
    listeners.remove(listener);
  }

  public static function forget(?modId:String):Void
  {
    if (modId == null) schemas.clear();
    else
      schemas.remove(modId);
  }

  static function readSchema(modId:String):Null<String>
  {
    if (reader != null) return reader(modId);
    final meta = Polymod.getModMetadata(modId);
    final fs = Polymod.getFileSystem();
    if (meta == null || fs == null || meta.modPath == null) return null;
    final path:String = Util.pathJoin(meta.modPath, polymod.PolymodConfig.settingsFile);
    try
    {
      return fs.exists(path) ? fs.getFileContent(path) : null;
    }
    catch (e:Dynamic)
    {
      return null;
    }
  }

  public static function definitions(modId:String):Array<ModSetting>
  {
    final cached:Null<Array<ModSetting>> = schemas.get(modId);
    if (cached != null) return cached;
    final text:Null<String> = readSchema(modId);
    final result:Array<ModSetting> = text == null ? [] : parse(text);
    schemas.set(modId, result);
    return result;
  }

  public static function hasSettings(modId:String):Bool
  {
    return definitions(modId).length > 0;
  }

  public static function definition(modId:String, id:String):Null<ModSetting>
  {
    for (setting in definitions(modId))
      if (setting.id == id) return setting;
    return null;
  }

  public static function categories(modId:String):Array<String>
  {
    final result:Array<String> = [];
    for (setting in definitions(modId))
      if (!result.contains(setting.category)) result.push(setting.category);
    return result;
  }

  public static function parse(text:String):Array<ModSetting>
  {
    final result:Array<ModSetting> = [];
    var data:Dynamic;
    try
    {
      data = Json.parse(text);
    }
    catch (e:Dynamic)
    {
      Polymod.warning(MOD_LOAD_FAILED, 'Could not read mod settings: $e');
      return result;
    }
    final list:Dynamic = Std.isOfType(data, Array) ? data : Reflect.field(data, 'settings');
    if (!Std.isOfType(list, Array)) return result;
    final seen:Map<String, Bool> = [];
    for (raw in (list : Array<Dynamic>))
    {
      final setting:Null<ModSetting> = parseOne(raw);
      if (setting == null || seen.exists(setting.id)) continue;
      seen.set(setting.id, true);
      result.push(setting);
    }
    return result;
  }

  static function field(raw:Dynamic, names:Array<String>):Dynamic
  {
    for (name in names)
    {
      final value:Dynamic = Reflect.field(raw, name);
      if (value != null) return value;
    }
    return null;
  }

  static function number(value:Dynamic, fallback:Null<Float>):Null<Float>
  {
    if (value == null) return fallback;
    if (Std.isOfType(value, Float) || Std.isOfType(value, Int)) return (value : Float);
    final parsed:Float = Std.parseFloat(Std.string(value));
    return Math.isNaN(parsed) ? fallback : parsed;
  }

  static function parseOne(raw:Dynamic):Null<ModSetting>
  {
    if (raw == null) return null;
    final id:Null<Dynamic> = field(raw, ['id', 'save', 'variable', 'name']);
    if (id == null || Std.string(id).length == 0) return null;
    final rawType:String = Std.string(field(raw, ['type']) ?? '').toLowerCase();
    final options:Null<Array<String>> = Std.isOfType(field(raw, ['options', 'choices', 'values']), Array) ? [for (o in (field(raw, ['options', 'choices', 'values']) : Array<Dynamic>)) Std.string(o)] : null;
    final type:ModSettingType = switch (rawType)
    {
      case 'bool' | 'boolean' | 'toggle' | 'checkbox': BOOL;
      case 'int' | 'integer': INT;
      case 'number' | 'float' | 'percent' | 'slider': NUMBER;
      case 'choice' | 'string' | 'list' | 'select' | 'enum': options != null ? CHOICE : TEXT;
      case 'text' | 'input': TEXT;
      case 'color' | 'colour': COLOR;
      case 'key' | 'keybind': KEY;
      default:
        final value:Dynamic = field(raw, ['default', 'defaultValue', 'value']);
        if (options != null) CHOICE;
        else if (Std.isOfType(value, Bool)) BOOL;
        else if (Std.isOfType(value, Int)) INT;
        else if (Std.isOfType(value, Float)) NUMBER;
        else
          TEXT;
    };
    final setting:ModSetting = {
      id: Std.string(id),
      type: type,
      label: Std.string(field(raw, ['label', 'title', 'displayName', 'name']) ?? id),
      description: Std.string(field(raw, ['description', 'desc', 'hint']) ?? ''),
      category: Std.string(field(raw, ['category', 'group', 'section']) ?? ''),
      defaultValue: null,
      min: number(field(raw, ['min', 'minValue']), null),
      max: number(field(raw, ['max', 'maxValue']), null),
      step: number(field(raw, ['step', 'changeValue', 'increment']), null),
      options: options,
      optionLabels: Std.isOfType(field(raw, ['optionLabels', 'labels']), Array) ? [for (o in (field(raw, ['optionLabels', 'labels']) : Array<Dynamic>)) Std.string(o)] : null,
      maxLength: Std.int(number(field(raw, ['maxLength', 'length']), 0)),
      restart: field(raw, ['restart', 'requiresRestart']) == true
    };
    if (rawType == 'percent')
    {
      if (setting.min == null) setting.min = 0;
      if (setting.max == null) setting.max = 1;
      if (setting.step == null) setting.step = 0.01;
    }
    setting.defaultValue = coerce(setting, field(raw, ['default', 'defaultValue', 'value', 'keyboard']), true);
    return setting;
  }

  public static function coerce(setting:ModSetting, value:Dynamic, ?useFallback:Bool = true):Dynamic
  {
    switch (setting.type)
    {
      case BOOL:
        if (Std.isOfType(value, Bool)) return value;
        if (value == null) return useFallback ? (setting.defaultValue ?? false) : false;
        final text:String = Std.string(value).toLowerCase();
        return text == 'true' || text == '1' || text == 'on' || text == 'yes';
      case NUMBER | INT:
        var result:Null<Float> = number(value, null);
        if (result == null) result = useFallback && setting.defaultValue != null ? (setting.defaultValue : Float) : (setting.min ?? 0);
        if (setting.min != null && result < setting.min) result = setting.min;
        if (setting.max != null && result > setting.max) result = setting.max;
        if (setting.type == INT) return Math.round(result);
        if (setting.step != null && setting.step > 0)
        {
          final base:Float = setting.min ?? 0;
          result = base + Math.round((result - base) / setting.step) * setting.step;
          result = Math.round(result * 1000000) / 1000000;
        }
        return result;
      case CHOICE:
        final options:Array<String> = setting.options ?? [];
        final text:String = value == null ? '' : Std.string(value);
        if (options.contains(text)) return text;
        if (Std.isOfType(value, Int) && (value : Int) >= 0 && (value : Int) < options.length) return options[(value : Int)];
        if (useFallback && setting.defaultValue != null && options.contains(Std.string(setting.defaultValue))) return setting.defaultValue;
        return options.length > 0 ? options[0] : '';
      case COLOR:
        final text:String = value == null ? '' : Std.string(value);
        final match:EReg = ~/^(?:#|0x)?([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/;
        if (match.match(text)) return '#' + match.matched(1).toUpperCase();
        if (Std.isOfType(value, Int)) return '#' + StringTools.hex((value : Int) & 0xFFFFFF, 6);
        return useFallback && setting.defaultValue != null ? setting.defaultValue : '#FFFFFF';
      case TEXT | KEY:
        var text:String = value == null ? (useFallback && setting.defaultValue != null ? Std.string(setting.defaultValue) : '') : Std.string(value);
        if (setting.maxLength != null && setting.maxLength > 0 && text.length > setting.maxLength) text = text.substr(0, setting.maxLength);
        return text;
    }
  }

  public static function get(modId:String, id:String, ?fallback:Dynamic):Dynamic
  {
    final setting:Null<ModSetting> = definition(modId, id);
    final stored:Dynamic = ModStorage.get(modId, PREFIX + id, null);
    if (setting == null) return stored ?? fallback;
    return stored == null ? setting.defaultValue : coerce(setting, stored);
  }

  public static function getBool(modId:String, id:String, fallback:Bool = false):Bool
  {
    final value:Dynamic = get(modId, id, fallback);
    return value == true;
  }

  public static function getFloat(modId:String, id:String, fallback:Float = 0):Float
  {
    final value:Null<Float> = number(get(modId, id, fallback), fallback);
    return value ?? fallback;
  }

  public static function getString(modId:String, id:String, fallback:String = ''):String
  {
    final value:Dynamic = get(modId, id, fallback);
    return value == null ? fallback : Std.string(value);
  }

  public static function set(modId:String, id:String, value:Dynamic):Dynamic
  {
    final setting:Null<ModSetting> = definition(modId, id);
    final result:Dynamic = setting == null ? value : coerce(setting, value);
    ModStorage.set(modId, PREFIX + id, result);
    for (listener in listeners.copy())
      listener(modId, id, result);
    return result;
  }

  public static function cycle(modId:String, id:String, direction:Int = 1):Dynamic
  {
    final setting:Null<ModSetting> = definition(modId, id);
    if (setting == null) return null;
    final current:Dynamic = get(modId, id);
    return switch (setting.type)
    {
      case BOOL: set(modId, id, current != true);
      case CHOICE:
        final options:Array<String> = setting.options ?? [];
        if (options.length == 0) current;
        else
        {
          final index:Int = Std.int(Math.max(0, options.indexOf(Std.string(current))));
          set(modId, id, options[((index + direction) % options.length + options.length) % options.length]);
        }
      case NUMBER | INT:
        final step:Float = setting.step ?? (setting.type == INT ? 1 : 0.1);
        set(modId, id, (current : Float) + step * direction);
      default: current;
    }
  }

  public static function isDefault(modId:String, id:String):Bool
  {
    final setting:Null<ModSetting> = definition(modId, id);
    return setting == null || Std.string(get(modId, id)) == Std.string(setting.defaultValue);
  }

  public static function reset(modId:String, ?id:String):Void
  {
    for (setting in definitions(modId))
    {
      if (id != null && setting.id != id) continue;
      ModStorage.remove(modId, PREFIX + setting.id);
      for (listener in listeners.copy())
        listener(modId, setting.id, setting.defaultValue);
    }
  }

  public static function values(modId:String):Map<String, Dynamic>
  {
    return [for (setting in definitions(modId)) setting.id => get(modId, setting.id)];
  }

  public static function display(setting:ModSetting, value:Dynamic):String
  {
    return switch (setting.type)
    {
      case BOOL: value == true ? 'On' : 'Off';
      case CHOICE:
        final options:Array<String> = setting.options ?? [];
        final index:Int = options.indexOf(Std.string(value));
        setting.optionLabels != null && index >= 0 && index < setting.optionLabels.length ? setting.optionLabels[index] : Std.string(value);
      default: Std.string(value);
    }
  }

  public static function summary(modId:String):String
  {
    final lines:Array<String> = [];
    for (setting in definitions(modId))
      lines.push('${setting.id} (${setting.type}) = ${display(setting, get(modId, setting.id))}${isDefault(modId, setting.id) ? '' : ' *'}');
    return lines.length == 0 ? 'No settings' : lines.join('\n');
  }
}
