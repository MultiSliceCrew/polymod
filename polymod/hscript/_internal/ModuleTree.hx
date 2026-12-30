package polymod.hscript._internal;

import polymod.hscript._internal.Expr;

/**
 * Scripts read from the disk are made of objects with fields added one by one, which are slow to read on C++.
 * This makes the same objects as the parser, with all their fields from the start.
 */
class ModuleTree
{
  public static function rebuild(decls:Array<ModuleDecl>):Array<ModuleDecl>
  {
    return [for (decl in decls) rebuildDecl(decl)];
  }

  static function rebuildDecl(decl:ModuleDecl):ModuleDecl
  {
    return switch (decl)
    {
      case DClass(c):
        DClass(
          {
            name: c.name,
            meta: rebuildMeta(c.meta),
            params: c.params,
            extend: c.extend,
            implement: c.implement,
            fields: rebuildFields(c.fields),
            isPrivate: c.isPrivate,
            isExtern: c.isExtern,
            isFinal: c.isFinal,
            pkg: c.pkg,
            imports: c.imports,
            importsToValidate: c.importsToValidate,
            usings: c.usings,
            usingsToValidate: c.usingsToValidate,
            staticFields: rebuildFields(c.staticFields),
            origin: c.origin
          });
      default: decl;
    }
  }

  static function rebuildFields(fields:Array<FieldDecl>):Array<FieldDecl>
  {
    if (fields == null) return null;
    return [
      for (field in fields)
        {
          name: field.name,
          meta: rebuildMeta(field.meta),
          kind: rebuildKind(field.kind),
          access: field.access
        }
    ];
  }

  static function rebuildKind(kind:FieldKind):FieldKind
  {
    return switch (kind)
    {
      case KFunction(f):
        KFunction(
          {
            args: Tools.mapArguments(f.args, rebuildExpr),
            expr: rebuildExpr(f.expr),
            ret: f.ret,
            isdynamic: f.isdynamic,
            isoverride: f.isoverride,
            isfinal: f.isfinal
          });
      case KVar(v):
        KVar(
          {
            get: v.get,
            set: v.set,
            type: v.type,
            expr: rebuildExpr(v.expr),
            isfinal: v.isfinal
          });
    }
  }

  static function rebuildMeta(meta:Metadata):Metadata
  {
    if (meta == null) return null;
    return [for (entry in meta) {name: entry.name, params: entry.params == null ? null : [for (param in entry.params) rebuildExpr(param)]}];
  }

  static function rebuildExpr(e:Expr):Expr
  {
    return e == null ? null : Tools.map(e, rebuildExpr);
  }
}
