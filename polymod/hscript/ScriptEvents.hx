package polymod.hscript;

import polymod.Polymod;

typedef ScriptEventListener =
{
  var callback:Dynamic;
  var priority:Int;
  var once:Bool;
  var owner:Null<String>;
}

class ScriptEvents
{
  static var listeners:Map<String, Array<ScriptEventListener>> = [];

  public static function on(name:String, callback:Dynamic, priority:Int = 0, ?owner:String):Void
  {
    add(name, callback, priority, false, owner);
  }

  public static function once(name:String, callback:Dynamic, priority:Int = 0, ?owner:String):Void
  {
    add(name, callback, priority, true, owner);
  }

  public static function off(name:String, ?callback:Dynamic):Void
  {
    var list:Null<Array<ScriptEventListener>> = listeners.get(name);
    if (list == null) return;
    if (callback == null)
    {
      listeners.remove(name);
      return;
    }
    for (listener in list.copy())
      if (Reflect.compareMethods(listener.callback, callback) || listener.callback == callback) list.remove(listener);
    if (list.length == 0) listeners.remove(name);
  }

  public static function offOwner(owner:String):Void
  {
    for (name in [for (key in listeners.keys()) key])
    {
      var list:Array<ScriptEventListener> = listeners.get(name);
      for (listener in list.copy())
        if (listener.owner == owner) list.remove(listener);
      if (list.length == 0) listeners.remove(name);
    }
  }

  public static function has(name:String):Bool
  {
    var list:Null<Array<ScriptEventListener>> = listeners.get(name);
    return list != null && list.length > 0;
  }

  public static function count(name:String):Int
  {
    return listeners.get(name)?.length ?? 0;
  }

  public static function list():Array<String>
  {
    return [for (key in listeners.keys()) key];
  }

  public static function emit(name:String, ?args:Array<Dynamic>):Bool
  {
    var list:Null<Array<ScriptEventListener>> = listeners.get(name);
    if (list == null || list.length == 0) return true;
    var cancelled:Bool = false;
    for (listener in list.copy())
    {
      if (listener.once) list.remove(listener);
      var result:Dynamic = null;
      try
      {
        result = Reflect.callMethod(null, listener.callback, args ?? []);
      }
      catch (error:Dynamic)
      {
        Polymod.error(SCRIPT_RUNTIME_EXCEPTION, 'Error in a listener of script event "$name": $error', SCRIPT_RUNTIME);
      }
      if (result == false) cancelled = true;
    }
    if (list.length == 0) listeners.remove(name);
    return !cancelled;
  }

  public static function collect(name:String, ?args:Array<Dynamic>):Array<Dynamic>
  {
    var results:Array<Dynamic> = [];
    var list:Null<Array<ScriptEventListener>> = listeners.get(name);
    if (list == null) return results;
    for (listener in list.copy())
    {
      if (listener.once) list.remove(listener);
      try
      {
        results.push(Reflect.callMethod(null, listener.callback, args ?? []));
      }
      catch (error:Dynamic)
      {
        Polymod.error(SCRIPT_RUNTIME_EXCEPTION, 'Error in a listener of script event "$name": $error', SCRIPT_RUNTIME);
      }
    }
    if (list.length == 0) listeners.remove(name);
    return results;
  }

  public static function clear():Void
  {
    listeners = [];
  }

  static function add(name:String, callback:Dynamic, priority:Int, once:Bool, owner:Null<String>):Void
  {
    if (callback == null) return;
    var list:Null<Array<ScriptEventListener>> = listeners.get(name);
    if (list == null)
    {
      list = [];
      listeners.set(name, list);
    }
    var listener:ScriptEventListener = {
      callback: callback,
      priority: priority,
      once: once,
      owner: owner
    };
    var index:Int = 0;
    while (index < list.length && list[index].priority >= priority) index++;
    list.insert(index, listener);
  }
}
