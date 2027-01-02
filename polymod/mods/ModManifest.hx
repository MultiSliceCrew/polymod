package polymod.mods;

import haxe.Json;
import polymod.format.JsonTolerant;
import polymod.hscript._internal.Tools;
import polymod.util.VersionUtil;

using StringTools;

enum abstract ModFieldType(String) to String
{
  var ID = 'id';
  var TEXT = 'text';
  var URL = 'url';
  var VERSION = 'version';
  var RULE = 'rule';
  var BOOL = 'bool';
  var PEOPLE = 'people';
  var IDS = 'ids';
  var TEXTS = 'texts';
  var RULES = 'rules';
  var OBJECT = 'object';
  var LIST = 'list';
}

typedef ModField =
{
  var name:String;
  var type:ModFieldType;
  var about:String;
  @:optional var target:String;
  @:optional var aliases:Array<String>;
  @:optional var required:Bool;
  @:optional var file:Void->String;
}

typedef ModManifestIssue =
{
  var field:String;
  var message:String;
  var serious:Bool;
}

@:nullSafety(Off)
class ModManifest
{
  public static var file:String = 'mod.json';

  public static var schemaUrl:String = '';

  public static final FIELDS:Array<ModField> = [
    {name: 'id', type: ID, about: 'A name for other mods and saves, without spaces, better in lower case. It never changes.', required: true, target: 'id'},
    {name: 'name', type: TEXT, about: 'The name that players see.', required: true, target: 'title', aliases: ['title']},
    {name: 'version', type: VERSION, about: 'The version of the mod, such as 1.2.0.', required: true, target: 'mod_version', aliases: ['mod_version', 'modVersion']},
    {name: 'description', type: TEXT, about: 'What the mod is about.', target: 'description'},
    {name: 'authors', type: PEOPLE, about: 'Who made it: names, or objects with name, role, url and email.', target: 'contributors', aliases: ['author', 'contributors', 'credits']},
    {name: 'license', type: TEXT, about: 'What other people can do with it, such as CC BY 4.0.', target: 'license'},
    {name: 'homepage', type: URL, about: 'The page of the mod.', target: 'homepage', aliases: ['website', 'url']},
    {name: 'update', type: TEXT, about: 'Where new versions are announced.', target: 'updateUrl', aliases: ['updateUrl']},
    {name: 'game', type: RULE, about: 'The versions of the game it works with, such as >=0.1.0.'},
    {name: 'api', type: VERSION, about: 'The version of the mod API it was made for.', target: 'api_version', aliases: ['api_version', 'apiVersion']},
    {name: 'global', type: BOOL, about: 'Whether its scripts run in the songs of every mod.', target: 'isGlobal', aliases: ['isGlobal']},
    {name: 'dependencies', type: RULES, about: 'The mods it needs, with the versions that work.', target: 'dependencies', aliases: ['requires']},
    {name: 'optional', type: RULES, about: 'Mods that load first when they are there.', target: 'optionalDependencies', aliases: ['optionalDependencies']},
    {name: 'incompatible', type: IDS, about: 'Mods that can\'t be on at the same time.', target: 'incompatible', aliases: ['conflicts']},
    {name: 'loadAfter', type: IDS, about: 'Mods that load before this one.', target: 'loadAfter'},
    {name: 'loadBefore', type: IDS, about: 'Mods that load after this one.', target: 'loadBefore'},
    {name: 'permissions', type: TEXTS, about: 'What its scripts need to use.', target: 'permissions'},
    {name: 'ignore', type: TEXTS, about: 'Files and folders of the mod that the game doesn\'t use.', target: 'ignore'},
    {name: 'keep', type: TEXTS, about: 'Files and folders that stay like they are when the mod is updated, such as saves.', target: 'keep'},
    {name: 'settings', type: LIST, about: 'The options that players can change.', file: () -> PolymodConfig.settingsFile},
    {name: 'conditions', type: OBJECT, about: 'Folders that are only used when something is true.', file: () -> PolymodConfig.conditionsFile},
    {name: 'registries', type: OBJECT, about: 'Kinds of content of its own, that other mods can add to.', file: () -> ModRegistry.file},
    {name: 'redirects', type: OBJECT, about: 'Files that are somewhere else.', file: () -> PolymodConfig.redirectFile},
    {name: 'metadata', type: OBJECT, about: 'Anything else that the game or a script reads.', target: 'metadata'}
  ];

  static final ID_FORM:EReg = ~/^[A-Za-z0-9][A-Za-z0-9._-]*$/;

  static final PERSON:Array<String> = ['name', 'role', 'url', 'email'];

  public final data:Dynamic;

  public final issues:Array<ModManifestIssue> = [];

  public final readable:Bool;

  function new(data:Dynamic, readable:Bool)
  {
    this.data = data;
    this.readable = readable;
  }

  public static function parse(text:Null<String>):ModManifest
  {
    var data:Dynamic = null;
    var reason:Null<String> = 'it is empty';
    if (text != null && text.trim().length > 0)
    {
      data = JsonTolerant.tryParse(text);
      reason = data == null ? JsonTolerant.problem(text) ?? 'it is not JSON' : null;
      if (data != null && !isObject(data)) reason = 'it has to start with { and end with }';
    }
    final manifest:ModManifest = new ModManifest(reason == null ? data : {}, reason == null);
    if (reason != null) manifest.issue('', '$file can\'t be read, $reason.', true);
    else
      manifest.check();
    return manifest;
  }

  public static function field(name:String):Null<ModField>
  {
    for (entry in FIELDS)
      if (entry.name == name || (entry.aliases != null && entry.aliases.contains(name))) return entry;
    return null;
  }

  public function get(name:String):Dynamic
  {
    final entry:Null<ModField> = field(name);
    if (entry == null) return Reflect.field(data, name);
    if (Reflect.hasField(data, entry.name)) return Reflect.field(data, entry.name);
    if (entry.aliases != null) for (alias in entry.aliases)
      if (Reflect.hasField(data, alias)) return Reflect.field(data, alias);
    return null;
  }

  public function text(name:String, fallback:String = ''):String
  {
    final value:Dynamic = get(name);
    return value == null ? fallback : Std.string(value);
  }

  public function isValid():Bool
  {
    for (entry in issues)
      if (entry.serious) return false;
    return true;
  }

  function issue(field:String, message:String, serious:Bool = false):Void
  {
    issues.push({field: field, message: message, serious: serious});
  }

  function check():Void
  {
    final names:Array<String> = [for (entry in FIELDS) entry.name];
    for (name in Reflect.fields(data))
    {
      if (name.startsWith("$") || field(name) != null) continue;
      final near:Null<String> = Tools.suggest(name, names);
      issue(name, near == null ? '"$name" is not a field of $file. Put your own values in "metadata".' : '"$name" is not a field of $file, did you mean "$near"?');
    }
    for (entry in FIELDS)
    {
      final value:Dynamic = get(entry.name);
      if (value == null)
      {
        if (entry.required == true) issue(entry.name, '"${entry.name}" is missing. ${entry.about}', entry.name == 'id');
        continue;
      }
      final wrong:Null<String> = problemOf(entry.type, value);
      if (wrong != null) issue(entry.name, '"${entry.name}" $wrong', entry.type == RULE || entry.type == RULES || entry.type == VERSION);
    }
  }

  static function problemOf(type:ModFieldType, value:Dynamic):Null<String>
  {
    return switch (type)
    {
      case ID: isText(value) && ID_FORM.match(value) ? null : 'can only have letters without accents, numbers, "-", "_" and ".".';
      case TEXT: isText(value) || Std.isOfType(value, Float) ? null : 'has to be text.';
      case URL: isText(value) && (value == '' || ~/^https?:\/\//i.match(value)) ? null : 'has to start with https://.';
      case VERSION: VersionUtil.isValid(VersionUtil.coerce(value, 'x')) ? null : 'has to be a version, such as "1.0.0".';
      case RULE: isRule(value) ? null : 'has to be a version, such as ">=1.0.0".';
      case BOOL: Std.isOfType(value, Bool) ? null : 'has to be true or false.';
      case IDS | TEXTS: isText(value) || (isList(value) && Lambda.foreach((value : Array<Dynamic>), isText)) ? null : 'has to be a list of texts.';
      case RULES: problemOfRules(value);
      case PEOPLE: problemOfPeople(value);
      case OBJECT: isObject(value) ? null : 'has to be an object, between { and }.';
      case LIST: isList(value) || isObject(value) ? null : 'has to be a list, between [ and ].';
    }
  }

  static function problemOfRules(value:Dynamic):Null<String>
  {
    if (isText(value) || isList(value)) return null;
    if (!isObject(value)) return 'has to be an object, such as {"other-mod": ">=1.0.0"}.';
    for (id in Reflect.fields(value))
      if (!isRule(Reflect.field(value, id))) return 'has a version of $id that can\'t be read: "${Reflect.field(value, id)}".';
    return null;
  }

  static function problemOfPeople(value:Dynamic):Null<String>
  {
    if (isText(value)) return null;
    final list:Array<Dynamic> = isList(value) ? value : [value];
    for (person in list)
    {
      if (isText(person)) continue;
      if (!isObject(person) || !isText(Reflect.field(person, 'name'))) return 'has a person without a name.';
      for (key in Reflect.fields(person))
        if (!PERSON.contains(key)) return 'has a person with "$key", only ${PERSON.join(', ')} can be used.';
    }
    return null;
  }

  static function isRule(value:Dynamic):Bool
  {
    if (Std.isOfType(value, Float)) return true;
    if (!isText(value)) return false;
    final text:String = (value : String).trim();
    if (text == '*' || text == '') return true;
    return ~/^(\s*(\^|~|>=|<=|>|<|=)?\s*v?[0-9]+(\.([0-9]+|x|\*))*([-+][0-9A-Za-z.-]+)?\s*(\|\||-|,|\s)?)+$/.match(text);
  }

  static inline function isText(value:Dynamic):Bool
  {
    return Std.isOfType(value, String);
  }

  static inline function isList(value:Dynamic):Bool
  {
    return Std.isOfType(value, Array);
  }

  static function isObject(value:Dynamic):Bool
  {
    return value != null && Reflect.isObject(value) && !isText(value) && !isList(value);
  }

  public function toMetadata(fallbackId:String = ''):Dynamic
  {
    final result:Dynamic = {};
    for (entry in FIELDS)
    {
      if (entry.target == null) continue;
      final value:Dynamic = get(entry.name);
      if (value != null) Reflect.setField(result, entry.target, value);
    }
    if (text('id') == '') Reflect.setField(result, 'id', fallbackId);
    if (text('name') == '') Reflect.setField(result, 'title', text('id', fallbackId));
    final game:Dynamic = get('game');
    if (game != null)
    {
      final extra:Dynamic = isObject(Reflect.field(result, 'metadata')) ? Reflect.copy(Reflect.field(result, 'metadata')) : {};
      Reflect.setField(extra, 'game', Std.string(game));
      Reflect.setField(result, 'metadata', extra);
    }
    return result;
  }

  public function sections():Map<String, String>
  {
    final result:Map<String, String> = [];
    for (entry in FIELDS)
    {
      if (entry.file == null) continue;
      final value:Dynamic = get(entry.name);
      if (value != null) result.set(entry.file(), Json.stringify(value));
    }
    return result;
  }

  public static function fromMetadata(metadata:Dynamic, ?sections:Map<String, Dynamic>, fallbackId:String = ''):Dynamic
  {
    final extra:Dynamic = isObject(Reflect.field(metadata, 'metadata')) ? Reflect.copy(Reflect.field(metadata, 'metadata')) : null;
    final parts:Array<String> = [];
    if (schemaUrl != '') parts.push('  "$$schema": ${Json.stringify(schemaUrl)}');
    for (entry in FIELDS)
    {
      var value:Dynamic = null;
      if (entry.file != null) value = sections == null ? null : sections.get(entry.file());
      else if (entry.name == 'game') value = extra == null ? null : Reflect.field(extra, 'game');
      else if (entry.target != null) value = Reflect.field(metadata, entry.target);
      if (entry.name == 'metadata' && extra != null)
      {
        Reflect.deleteField(extra, 'game');
        value = extra;
      }
      if (entry.name == 'id' && (value == null || value == '')) value = ID_FORM.match(fallbackId) ? fallbackId : idFrom(fallbackId);
      if (isBlank(value)) continue;
      if (entry.type == PEOPLE) value = shortPeople(value);
      parts.push('  "${entry.name}": ${Json.stringify(value, null, '  ').replace('\n', '\n  ')}');
    }
    return '{\n${parts.join(',\n')}\n}\n';
  }

  static function shortPeople(value:Dynamic):Dynamic
  {
    if (!isList(value)) return value;
    return [
      for (person in (value : Array<Dynamic>))
        if (isObject(person) && Reflect.fields(person).length == 1 && isText(Reflect.field(person, 'name'))) Reflect.field(person, 'name'); else person
    ];
  }

  static function isBlank(value:Dynamic):Bool
  {
    if (value == null || value == '' || value == false) return true;
    if (isList(value)) return (value : Array<Dynamic>).length == 0;
    return isObject(value) && Reflect.fields(value).length == 0;
  }

  public static function idFrom(name:String):String
  {
    var id:String = ~/[^a-z0-9._]+/g.replace(name.trim().toLowerCase(), '-');
    while (id.startsWith('-') || id.startsWith('.')) id = id.substr(1);
    while (id.endsWith('-') || id.endsWith('.')) id = id.substr(0, id.length - 1);
    return id == '' ? 'my-mod' : id;
  }

  public static function schema(title:String = 'Mod'):Dynamic
  {
    final properties:Dynamic = {};
    Reflect.setField(properties, "$schema", {type: 'string'});
    final required:Array<String> = [];
    for (entry in FIELDS)
    {
      final value:Dynamic = schemaOf(entry.type);
      Reflect.setField(value, 'description', entry.about);
      Reflect.setField(properties, entry.name, value);
      if (entry.required == true) required.push(entry.name);
    }
    final result:Dynamic = {title: title, type: 'object', properties: properties, required: required, additionalProperties: false};
    Reflect.setField(result, "$schema", 'http://json-schema.org/draft-07/schema#');
    return result;
  }

  static function schemaOf(type:ModFieldType):Dynamic
  {
    return switch (type)
    {
      case ID: {type: 'string', pattern: '^[A-Za-z0-9][A-Za-z0-9._-]*$'};
      case TEXT: {type: 'string'};
      case URL: {type: 'string', format: 'uri'};
      case VERSION: {type: 'string', pattern: '^v?[0-9]+(\\.[0-9]+)*'};
      case RULE: {type: 'string'};
      case BOOL: {type: 'boolean'};
      case IDS | TEXTS: {type: 'array', items: {type: 'string'}};
      case RULES: {type: 'object', additionalProperties: {type: 'string'}};
      case OBJECT: {type: 'object'};
      case LIST: {type: ['array', 'object']};
      case PEOPLE:
        {
          type: 'array',
          items: {
            anyOf: ([
              {type: 'string'},
              {
                type: 'object',
                properties: {name: {type: 'string'}, role: {type: 'string'}, url: {type: 'string'}, email: {type: 'string'}},
                required: ['name'],
                additionalProperties: false
              }
            ] : Array<Dynamic>)
          }
        };
    }
  }
}
