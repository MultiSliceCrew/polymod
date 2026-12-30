package polymod.hscript._internal;

import polymod.hscript._internal.Expr;
import polymod.util.Util;

/**
 * The part of `Reflect` and `Type` that has to know about classes, objects and enums made in scripts.
 * The native functions only see the objects of the interpreter behind them.
 */
@:access(polymod.hscript._internal.PolymodScriptClass)
@:access(polymod.hscript._internal.PolymodEnum)
class ScriptReflection
{
  /**
   * The classes whose functions are answered here when they are used with something made in a script.
   * A game that gives scripts its own version of `Reflect` or `Type` adds it to this list.
   */
  public static var classes:Array<Dynamic> = [Reflect, Type];

  /**
   * Whether a value is a class, an object, an enum or an enum value made in a script.
   */
  public static function isScripted(value:Dynamic):Bool
  {
    return value is PolymodScriptClass || value is PolymodStaticClassReference || value is PolymodEnum || value is PolymodEnum.PolymodEnumValue;
  }

  /**
   * Answer a function of `Reflect` or `Type`.
   * @param name The name of the function.
   * @param args What it is called with.
   * @return The result, or `null` when the native function has to be used.
   */
  public static function call(name:String, args:Array<Dynamic>):Null<ReflectionResult>
  {
    var target:Dynamic = args[0];

    if (target is String)
    {
      var found:Dynamic = switch (name)
      {
        case 'resolveClass': PolymodStaticClassReference.tryBuild(target);
        case 'resolveEnum': PolymodEnum.tryBuild(target);
        default: null;
      }
      return found == null ? null : {value: found};
    }

    if (target is PolymodScriptClass) return callObject(cast target, name, args);
    if (target is PolymodStaticClassReference) return callClass(cast target, name, args);
    if (target is PolymodEnum) return callEnum(cast target, name, args);
    if (target is PolymodEnum.PolymodEnumValue) return callEnumValue(cast target, name, args);
    return null;
  }

  static function callObject(object:PolymodScriptClass, name:String, args:Array<Dynamic>):Null<ReflectionResult>
  {
    var script:PolymodAbstractScriptClass = object;
    var field:String = args.length > 1 && args[1] is String ? args[1] : '';

    switch (name)
    {
      case 'field', 'getProperty', 'getField':
        return {value: has(object, field) ? script.fieldRead(field) : null};
      case 'setField', 'setProperty':
        if (has(object, field)) script.fieldWrite(field, args[2]);
        return {value: null};
      case 'hasField':
        return {value: has(object, field)};
      case 'fields', 'getFieldsOf':
        return {value: fieldNames(object._c, false, false)};
      case 'getInstanceFieldsOf':
        return {value: fieldNames(object._c, false, true)};
      case 'getClassFieldsOf':
        return {value: fieldNames(object._c, true, true)};
      case 'callMethod':
        if (args[1] is String) return {value: object.callFunction(args[1], args[2])};
        return {value: Reflect.callMethod(null, args[1], args[2])};
      case 'isObject':
        return {value: true};
      case 'isFunction', 'isEnumValue':
        return {value: false};
      case 'getClass':
        return {value: PolymodStaticClassReference.tryBuild(object.fullyQualifiedName) ?? new PolymodStaticClassReference(object._c)};
      case 'getClassNameOf':
        return {value: object.fullyQualifiedName};
      default:
        return null;
    }
  }

  static function callClass(cls:PolymodStaticClassReference, name:String, args:Array<Dynamic>):Null<ReflectionResult>
  {
    var field:String = args.length > 1 && args[1] is String ? args[1] : '';
    var path:String = cls.getFullyQualifiedName();

    switch (name)
    {
      case 'field', 'getProperty', 'getField':
        if (PolymodScriptClass.hasScriptClassStaticFunction(path, field))
        {
          return {value: Reflect.makeVarArgs((values:Array<Dynamic>) -> cls.callFunction(field, values))};
        }
        return {value: PolymodScriptClass.hasScriptClassStaticField(path, field) ? cls.getField(field) : null};
      case 'setField', 'setProperty':
        if (PolymodScriptClass.hasScriptClassStaticField(path, field)) cls.setField(field, args[2]);
        return {value: null};
      case 'hasField':
        return {value: PolymodScriptClass.hasScriptClassStaticField(path, field) || PolymodScriptClass.hasScriptClassStaticFunction(path, field)};
      case 'callMethod':
        if (args[1] is String) return {value: cls.callFunction(args[1], args[2])};
        return {value: Reflect.callMethod(null, args[1], args[2])};
      case 'fields', 'getFieldsOf', 'getClassFields':
        return {value: cls.cls == null ? [] : fieldNames(cls.cls, true, true)};
      case 'getInstanceFields':
        return {value: cls.cls == null ? [] : fieldNames(cls.cls, false, true)};
      case 'getClassName':
        return {value: path};
      case 'getSuperClass':
        return {value: superClass(cls.cls)};
      case 'createInstance':
        return {value: cls.instantiate(args[1] ?? [])};
      case 'createEmptyInstance':
        return {value: cls.instantiate([], false)};
      default:
        return null;
    }
  }

  static function callEnum(target:PolymodEnum, name:String, args:Array<Dynamic>):Null<ReflectionResult>
  {
    switch (name)
    {
      case 'getEnumConstructs':
        return {value: [for (field in target._e.fields) field.name]};
      case 'getEnumName':
        return {value: target.getFullName()};
      case 'createEnum':
        return {value: create(target, args[1], args[2])};
      case 'createEnumIndex':
        var field = target._e.fields[args[1]];
        return {value: field == null ? null : create(target, field.name, args[2])};
      case 'allEnums':
        return {value: [for (field in target._e.fields) if (field.args.length == 0) target.getField(field.name)]};
      default:
        return null;
    }
  }

  static function callEnumValue(target:PolymodEnum.PolymodEnumValue, name:String, args:Array<Dynamic>):Null<ReflectionResult>
  {
    switch (name)
    {
      case 'enumConstructor':
        return {value: target.value};
      case 'enumParameters':
        return {value: target.args == null ? [] : target.args.copy()};
      case 'enumIndex':
        return {value: indexOf(target)};
      case 'enumEq':
        return {value: args[1] is PolymodEnum.PolymodEnumValue && equals(target, args[1])};
      case 'getEnum':
        return {value: target.parentEnum};
      case 'isEnumValue':
        return {value: true};
      case 'isFunction', 'isObject':
        return {value: false};
      default:
        return null;
    }
  }

  /**
   * The position of an enum value among the values of its enum.
   */
  public static function indexOf(value:PolymodEnum.PolymodEnumValue):Int
  {
    var fields = value.parentEnum._e.fields;
    for (i in 0...fields.length)
      if (fields[i].name == value.value) return i;
    return -1;
  }

  /**
   * Whether two enum values are the same, with the same parameters.
   */
  public static function equals(a:PolymodEnum.PolymodEnumValue, b:PolymodEnum.PolymodEnumValue):Bool
  {
    if (!PolymodEnum.enumEq(a, b)) return false;

    var length:Int = a.args == null ? 0 : a.args.length;
    if (length != (b.args == null ? 0 : b.args.length)) return false;

    for (i in 0...length)
    {
      var left:Dynamic = a.args[i];
      var right:Dynamic = b.args[i];

      if (left is PolymodEnum.PolymodEnumValue && right is PolymodEnum.PolymodEnumValue)
      {
        if (!equals(left, right)) return false;
      }
      else if (Reflect.isEnumValue(left) && Reflect.isEnumValue(right))
      {
        if (!Type.enumEq(left, right)) return false;
      }
      else if (left != right) return false;
    }

    return true;
  }

  static function create(target:PolymodEnum, name:String, ?params:Array<Dynamic>):Dynamic
  {
    var field:Dynamic = target.getField(name);
    return field is PolymodEnum.PolymodEnumValue ? field : Reflect.callMethod(null, field, params ?? []);
  }

  static function has(object:PolymodScriptClass, name:String):Bool
  {
    var at:Dynamic = object;
    while (at is PolymodScriptClass)
    {
      var script:PolymodScriptClass = cast at;
      if (script.findVar(name) != null || script.hasScriptFunction(name)) return true;
      at = script.superClass;
    }
    return at != null && (Type.getClass(at) == null ? Reflect.hasField(at, name) : Type.getInstanceFields(Type.getClass(at)).contains(name));
  }

  static function fieldNames(cls:ClassDecl, isStatic:Bool, functions:Bool):Array<String>
  {
    var names:Array<String> = [];
    var at:Null<ClassDecl> = cls;
    while (at != null)
    {
      for (field in at.fields.concat(at.staticFields ?? []))
      {
        if (field.access.contains(AStatic) != isStatic || field.name == 'new' || names.contains(field.name)) continue;
        if (!functions && !field.kind.match(KVar(_))) continue;
        names.push(field.name);
      }
      if (isStatic) break;
      at = superClass(at)?.cls;
    }
    return names;
  }

  static function superClass(cls:Null<ClassDecl>):Null<PolymodStaticClassReference>
  {
    if (cls == null || cls.extend == null) return null;

    var name:String = switch (cls.extend)
    {
      case CTPath(path, _): path.join('.');
      default: return null;
    }

    var imported = cls.imports == null ? null : cls.imports.get(name);
    return PolymodStaticClassReference.tryBuild(name)
      ?? (imported == null ? null : PolymodStaticClassReference.tryBuild(imported.fullPath))
      ?? PolymodStaticClassReference.tryBuild((cls.pkg ?? []).concat([name]).join('.'));
  }
}

typedef ReflectionResult =
{
  var value:Dynamic;
}
