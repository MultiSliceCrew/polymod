package polymod.hscript;

import polymod.hscript._internal.PolymodScriptClass;

class ScriptInstances
{
  public static function listExtending(baseClassPath:String, sorted:Bool = true):Array<String>
  {
    var names:Array<String> = PolymodScriptClass.listScriptClassesExtending(baseClassPath);
    if (sorted) names.sort((a, b) -> a < b ? -1 : (a > b ? 1 : 0));
    return names;
  }

  public static function createAll<T>(baseClassPath:String, factory:String->Null<T>, ?filter:T->Bool):Array<T>
  {
    var result:Array<T> = [];
    for (name in listExtending(baseClassPath))
    {
      var instance:Null<T> = null;
      try
      {
        instance = factory(name);
      }
      catch (error:Dynamic)
      {
        ScriptErrors.add(name, 'new', null, Std.string(error));
        instance = null;
      }
      if (instance == null) continue;
      if (filter != null)
      {
        var keep:Bool = false;
        try
        {
          keep = filter(instance);
        }
        catch (error:Dynamic)
        {
          ScriptErrors.add(name, 'filter', null, Std.string(error));
        }
        if (!keep) continue;
      }
      result.push(instance);
    }
    return result;
  }

  public static function scriptClassOf(instance:Dynamic):Null<Dynamic>
  {
    if (instance == null) return null;
    try
    {
      return Reflect.field(instance, '_asc');
    }
    catch (_:Dynamic)
    {
      return null;
    }
  }

  public static function className(instance:Dynamic):Null<String>
  {
    return PolymodScriptBridge.getScriptClassName(scriptClassOf(instance));
  }

  public static function isScripted(instance:Dynamic):Bool
  {
    return scriptClassOf(instance) != null;
  }

  public static function has(instance:Dynamic, functionName:String):Bool
  {
    var asc:Dynamic = scriptClassOf(instance);
    if (asc == null) return false;
    return PolymodScriptBridge.findScript(asc, functionName) != null;
  }

  public static function call(instance:Dynamic, functionName:String, ?args:Array<Dynamic>):Dynamic
  {
    var asc:Dynamic = scriptClassOf(instance);
    if (asc == null) return null;
    var target:Dynamic = PolymodScriptBridge.findScript(asc, functionName);
    if (target == null) return null;
    try
    {
      return PolymodScriptBridge.callOn(target, functionName, args ?? []);
    }
    catch (error:Dynamic)
    {
      ScriptErrors.add(className(instance), functionName, null, Std.string(error));
      return null;
    }
  }

  public static function callAll(instances:Array<Dynamic>, functionName:String, ?args:Array<Dynamic>):Array<Dynamic>
  {
    var results:Array<Dynamic> = [];
    for (instance in instances.copy())
    {
      if (has(instance, functionName)) results.push(call(instance, functionName, args));
    }
    return results;
  }

  public static function callUntil(instances:Array<Dynamic>, functionName:String, ?args:Array<Dynamic>, stopValue:Dynamic = true):Bool
  {
    var stopped:Bool = false;
    for (instance in instances.copy())
    {
      if (!has(instance, functionName)) continue;
      if (call(instance, functionName, args) == stopValue) stopped = true;
    }
    return stopped;
  }

  public static function get(instance:Dynamic, fieldName:String):Dynamic
  {
    var asc:Dynamic = scriptClassOf(instance);
    if (asc == null) return Reflect.getProperty(instance, fieldName);
    return PolymodScriptBridge.fieldRead(asc, fieldName);
  }

  public static function set(instance:Dynamic, fieldName:String, value:Dynamic):Dynamic
  {
    var asc:Dynamic = scriptClassOf(instance);
    if (asc == null)
    {
      Reflect.setProperty(instance, fieldName, value);
      return value;
    }
    return PolymodScriptBridge.fieldWrite(asc, fieldName, value);
  }

  public static function setAll(instances:Array<Dynamic>, fieldName:String, value:Dynamic):Void
  {
    for (instance in instances)
      set(instance, fieldName, value);
  }
}
