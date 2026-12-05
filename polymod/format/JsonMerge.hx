package polymod.format;

/**
 * Deep merges JSON values.
 *
 * Objects merge key by key and other values replace. Directives in the patch:
 * - `"$replace": true` on an object replaces the base object instead of merging.
 * - `"$delete": ["key"]` removes keys from the base object.
 * - `{"$append": [...]}`, `{"$prepend": [...]}` and `{"$remove": [...]}` change a base array.
 * - `{"$insert": {"at": 2, "values": [...]}}` inserts into a base array.
 * - `{"$merge": [...], "$by": "id"}` merges array items that share the same `id`, and appends the rest.
 */
class JsonMerge
{
  public static var arrayKeys:Array<String> = [];

  public static function merge(base:Dynamic, patch:Dynamic):Dynamic
  {
    return mergeValue(copy(base), patch);
  }

  public static function mergeAll(base:Dynamic, patches:Array<Dynamic>):Dynamic
  {
    var result = copy(base);
    for (patch in patches)
      result = mergeValue(result, patch);
    return result;
  }

  static function mergeValue(base:Dynamic, patch:Dynamic):Dynamic
  {
    if (isObject(patch))
    {
      if (isArray(base) && hasArrayDirective(patch)) return applyArrayDirectives(base, patch);
      if (Reflect.field(patch, "$replace") == true || !isObject(base)) return strip(patch);

      final deletes:Dynamic = Reflect.field(patch, "$delete");
      if (isArray(deletes)) for (key in (deletes : Array<Dynamic>))
        Reflect.deleteField(base, Std.string(key));

      for (key in Reflect.fields(patch))
      {
        if (key == "$delete" || key == "$replace") continue;
        final value:Dynamic = Reflect.field(patch, key);
        Reflect.setField(base, key, Reflect.hasField(base, key) ? mergeValue(Reflect.field(base, key), value) : strip(value));
      }
      return base;
    }

    if (isArray(patch) && isArray(base) && arrayKeys.length > 0)
    {
      final key = commonKey(base, patch);
      if (key != null) return mergeBy(base, patch, key);
    }

    return copy(patch);
  }

  static function hasArrayDirective(patch:Dynamic):Bool
  {
    for (key in ["$append", "$prepend", "$remove", "$insert", "$merge"])
      if (Reflect.hasField(patch, key)) return true;
    return false;
  }

  static function applyArrayDirectives(base:Array<Dynamic>, patch:Dynamic):Array<Dynamic>
  {
    var result = base.copy();

    final remove:Dynamic = Reflect.field(patch, "$remove");
    if (isArray(remove)) for (item in (remove : Array<Dynamic>))
      result = [for (entry in result) if (!matches(entry, item)) entry];

    final merging:Dynamic = Reflect.field(patch, "$merge");
    if (isArray(merging))
    {
      final by:Null<String> = Reflect.field(patch, "$by") != null ? Std.string(Reflect.field(patch, "$by")) : commonKey(result, merging);
      result = by != null ? mergeBy(result, merging, by) : result.concat([for (item in (merging : Array<Dynamic>)) strip(item)]);
    }

    final insert:Dynamic = Reflect.field(patch, "$insert");
    if (isObject(insert) && isArray(Reflect.field(insert, "values")))
    {
      var at:Int = Std.int(Reflect.field(insert, "at") ?? result.length);
      if (at < 0) at = result.length + at + 1;
      at = at < 0 ? 0 : (at > result.length ? result.length : at);
      final values:Array<Dynamic> = Reflect.field(insert, "values");
      for (i in 0...values.length)
        result.insert(at + i, strip(values[i]));
    }

    final prepend:Dynamic = Reflect.field(patch, "$prepend");
    if (isArray(prepend)) result = [for (item in (prepend : Array<Dynamic>)) strip(item)].concat(result);

    final append:Dynamic = Reflect.field(patch, "$append");
    if (isArray(append)) for (item in (append : Array<Dynamic>))
      result.push(strip(item));

    return result;
  }

  static function mergeBy(base:Array<Dynamic>, patch:Array<Dynamic>, key:String):Array<Dynamic>
  {
    final result = base.copy();
    for (item in patch)
    {
      if (!isObject(item) || !Reflect.hasField(item, key))
      {
        result.push(strip(item));
        continue;
      }
      final id:Dynamic = Reflect.field(item, key);
      var found = false;
      for (i in 0...result.length)
      {
        if (isObject(result[i]) && Reflect.field(result[i], key) == id)
        {
          result[i] = mergeValue(result[i], item);
          found = true;
          break;
        }
      }
      if (!found) result.push(strip(item));
    }
    return result;
  }

  static function commonKey(base:Array<Dynamic>, patch:Array<Dynamic>):Null<String>
  {
    for (key in arrayKeys)
    {
      var all = true;
      for (item in base.concat(patch))
        if (!isObject(item) || !Reflect.hasField(item, key))
        {
          all = false;
          break;
        }
      if (all && base.length + patch.length > 0) return key;
    }
    return null;
  }

  static function matches(entry:Dynamic, pattern:Dynamic):Bool
  {
    if (isObject(pattern))
    {
      if (!isObject(entry)) return false;
      for (key in Reflect.fields(pattern))
        if (!equals(Reflect.field(entry, key), Reflect.field(pattern, key))) return false;
      return true;
    }
    return equals(entry, pattern);
  }

  public static function equals(a:Dynamic, b:Dynamic):Bool
  {
    if (isArray(a) && isArray(b))
    {
      final x:Array<Dynamic> = a;
      final y:Array<Dynamic> = b;
      if (x.length != y.length) return false;
      for (i in 0...x.length)
        if (!equals(x[i], y[i])) return false;
      return true;
    }
    if (isObject(a) && isObject(b))
    {
      final keys = Reflect.fields(a);
      if (keys.length != Reflect.fields(b).length) return false;
      for (key in keys)
        if (!Reflect.hasField(b, key) || !equals(Reflect.field(a, key), Reflect.field(b, key))) return false;
      return true;
    }
    return a == b;
  }

  static function strip(value:Dynamic):Dynamic
  {
    if (isObject(value))
    {
      if (hasArrayDirective(value))
      {
        return applyArrayDirectives([], value);
      }
      final result:Dynamic = {};
      for (key in Reflect.fields(value))
        if (key != "$replace" && key != "$delete") Reflect.setField(result, key, strip(Reflect.field(value, key)));
      return result;
    }
    if (isArray(value)) return [for (item in (value : Array<Dynamic>)) strip(item)];
    return value;
  }

  public static function copy(value:Dynamic):Dynamic
  {
    if (isObject(value))
    {
      final result:Dynamic = {};
      for (key in Reflect.fields(value))
        Reflect.setField(result, key, copy(Reflect.field(value, key)));
      return result;
    }
    if (isArray(value)) return [for (item in (value : Array<Dynamic>)) copy(item)];
    return value;
  }

  public static inline function isArray(value:Dynamic):Bool
  {
    return Std.isOfType(value, Array);
  }

  public static function isObject(value:Dynamic):Bool
  {
    return value != null && Type.typeof(value) == TObject;
  }
}
