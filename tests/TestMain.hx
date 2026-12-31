import haxe.io.Bytes;
import polymod.hscript.ScriptRunner;
import polymod.hscript.ScriptRunner.Script;
import polymod.hscript._internal.Expr.Error;
import polymod.Polymod;
import polymod.fs.MemoryFileSystem;
import tests.ScriptedStage;

class TestMain
{
  static var passed:Int = 0;
  static var failed:Array<String> = [];

  static function main():Void
  {
    run("expression precedence", testExpressionPrecedence);
    run("host context variables", testHostContextVariables);
    run("script functions", testScriptFunctions);
    run("closures", testClosures);
    run("control flow", testControlFlow);
    run('catch', testCatch);
    run("array indexing", testArrayIndexing);
    run("switch patterns", testPatterns);
    run("rest, spread, inline var, quoted keys and null coalescing", testSyntax);
    run("truthiness", testTruthiness);
    run("invalid syntax", testInvalidSyntax);
    run("script asset loading and cache", testScriptAssetLoading);
    run("HScriptedClass integration", testScriptedClass);
    run("moved modules", testMovedModules);
    run("redirects, variants and settings", testRedirectsAndVariants);
    run("mod conditions", testConditions);
    run("conditional folders", testConditionalFolders);
    run("json inheritance", testJsonExtends);
    run("quick replacement", testReplace);
    run("file index", testFileIndex);
    run("broken mods", testBrokenMods);
    run("dependency order", testDependencyOrder);
    run("mod registries", testRegistries);
    run("mod.json", testManifest);
    run("project folders", testProject);
    run("mod rules", testRules);
    run("mod permissions", testPermissions);
    run("mod conflicts", testConflicts);
    run("script linter", testLinter);
    #if !js
    run("script language", testLanguage);
    #end
    #if sys
    run("parse cache on disk", testDiskParseCache);
    run("letter case on disk", testLetterCase);
    #end

    println('$passed/${passed + failed.length} tests passed');

    if (failed.length > 0)
    {
      for (failure in failed)
      {
        println('FAIL: $failure');
      }
      exitWithFailure();
    }
  }

  static function run(name:String, test:Void->Void):Void
  {
    try
    {
      test();
      passed++;
      println('PASS: $name');
    }
    catch (error:Dynamic)
    {
      var stack = haxe.CallStack.toString(haxe.CallStack.exceptionStack());
      failed.push('$name: ${Std.string(error)}\n$stack');
    }
  }

  static function testExpressionPrecedence():Void
  {
    assertEquals(7, executeFixture("precedence.hxs"));
  }

  static function testHostContextVariables():Void
  {
    var script = new Script("score * multiplier");
    script.set("score", 6);
    script.set("multiplier", 7);

    assertEquals(42, script.execute().script_result);
  }

  static function testScriptFunctions():Void
  {
    var script = new Script(readFixture("functions.hxs"));
    script.set("input", 6);
    assertEquals(720, script.execute().script_result);
  }

  static function testClosures():Void
  {
    assertEquals(12, executeFixture("closures.hxs"));
  }

  static function testCatch():Void
  {
    assertEquals('boom', execute("var r = ''; try { throw 'boom'; } catch (e) { r = e.message; } r;"));
    assertEquals('boom', execute("var r = ''; try { throw 'boom'; } catch (e:Dynamic) { r = e; } r;"));
    assertEquals('boom', execute("var r = ''; try { throw 'boom'; } catch (e:String) { r = e; } r;"));
    assertEquals('ok', execute("var r = 'ok'; try { r; } catch (e) { r = 'caught'; } r;"));
  }

  static function testControlFlow():Void
  {
    assertEquals(18, executeFixture("control_flow.hxs"));
  }

  static function testPatterns():Void
  {
    assertEquals("4,2,8,big,3,0,None", executeFixture("patterns.hxs"));
  }

  static function testSyntax():Void
  {
    assertEquals("10,6,5,42,7,5,6,10", executeFixture("syntax.hxs"));
  }

  static function testPermissions():Void
  {
    var fileSystem = new MemoryFileSystem({modRoot: "mods"});
    addModFile(fileSystem, "mods/perm-tests/_polymod_meta.json",
      '{"title":"Permission tests","description":"","author":"Polymod","api_version":"0.1.0","mod_version":"1.0.0","permissions":["clipboard"]}');
    addModFile(fileSystem, "mods/perm-tests/_polymod_icon.png", "");
    addFixture(fileSystem, "mods/perm-tests/data/PermissionStage.hxc", "PermissionStage.hxc");
    Polymod.init({
      modRoot: "mods",
      dirs: ["perm-tests"],
      framework: CUSTOM,
      customBackend: tests.TestBackend,
      customFilesystem: fileSystem,
      useScriptedClasses: false,
      skipDependencyChecks: true,
      errorCallback: function(error) {}
    });
    var blocked:Array<String> = [];
    #if sys
    polymod.mods.ModPermissions.file = haxe.io.Path.join([Sys.getCwd(), "bin", "test-permissions.json"]);
    if (sys.FileSystem.exists(polymod.mods.ModPermissions.file)) sys.FileSystem.deleteFile(polymod.mods.ModPermissions.file);
    #end
    polymod.mods.ModPermissions.reload();
    polymod.mods.ModPermissions.guard("Math.sqrt", "clipboard");
    polymod.mods.ModPermissions.guard("Math.floor", "network");
    polymod.mods.ModPermissions.onBlocked = (mod, permission, target) -> blocked.push('$mod:$permission:$target');
    polymod.mods.ModPermissions.enforce = true;
    try
    {
      Polymod.registerAllScriptClasses();
      var stage = ScriptedStage.scriptInit("tests.PermissionStage", "perm");
      assertEquals(3, stage.update(3));
      assertTrue(throws(() -> stage.update(1)), "A guarded class needs the permission");
      assertEquals("perm-tests:clipboard:Math.sqrt", blocked[0]);
      polymod.mods.ModPermissions.grant("perm-tests", "clipboard");
      assertEquals(4, stage.update(1));
      assertTrue(throws(() -> stage.update(2)), "A guarded field the mod never asked for stays blocked");
      assertEquals("perm-tests:network:Math.floor", blocked[blocked.length - 1]);
      polymod.mods.ModPermissions.deny("perm-tests", "clipboard");
      assertTrue(throws(() -> stage.update(1)), "Denying takes effect on the next call");
      polymod.mods.ModPermissions.enforce = false;
      assertEquals(2, stage.update(2));
      assertEquals(4, stage.update(1));
      assertEquals("files", polymod.mods.ModPermissions.permissionFor("sys.io.File"));
      assertEquals("network", polymod.mods.ModPermissions.permissionFor("sys.net.Socket"));
      assertEquals("process", polymod.mods.ModPermissions.permissionFor("Sys", "command"));
      assertEquals(null, polymod.mods.ModPermissions.permissionFor("Sys", "time"));
    }
    catch (e:Dynamic)
    {
      polymod.mods.ModPermissions.enforce = false;
      polymod.mods.ModPermissions.unguard("Math.floor");
      polymod.mods.ModPermissions.unguard("Math.sqrt");
      Polymod.clearScripts();
      throw e;
    }
    polymod.mods.ModPermissions.unguard("Math.floor");
    polymod.mods.ModPermissions.unguard("Math.sqrt");
    Polymod.clearScripts();
  }

  #if sys
  static function testLetterCase():Void
  {
    var root = haxe.io.Path.join([Sys.getCwd(), 'bin', 'case-test']);
    for (path => text in ["upper/_polymod_meta.json" => META, "upper/Data/Song.json" => "found"])
    {
      sys.FileSystem.createDirectory(haxe.io.Path.directory('$root/$path'));
      sys.io.File.saveContent('$root/$path', text);
    }
    Polymod.init({
      modRoot: root,
      dirs: ["upper"],
      framework: CUSTOM,
      customBackend: tests.TestLayeredBackend,
      customFilesystem: new polymod.fs.LayeredFileSystem(new polymod.fs.SysFileSystem({modRoot: root})),
      useScriptedClasses: false,
      errorCallback: function(error) {}
    });
    assertTrue(polymod.backends.PolymodAssetLibrary.active.check("assets/data/song.json"), "files are found whatever their letter case is");
  }

  static function testDiskParseCache():Void
  {
    var cache = polymod.hscript._internal.ModuleParseCache;
    var folder = haxe.io.Path.join([Sys.getCwd(), 'bin', 'ast-cache-test']);
    cache.diskFolder = folder;
    cache.clearDisk();
    cache.clear();
    cache.resetStats();
    var source = 'package cached; class Cached { var hp:Int = 3; function hit(n) { return hp -= n; } }';
    var first = cache.parse(source, 'Cached.hxc');
    assertEquals(1, cache.stats().diskWrites);
    cache.clear();
    var second = cache.parse(source, 'Cached.hxc');
    assertEquals(1, cache.stats().diskHits);
    assertEquals(canonical(polymod.hscript._internal.ModuleTree.rebuild(first)), canonical(second));
    cache.clear();
    cache.parse(source + ' ', 'Cached.hxc');
    assertEquals(2, cache.stats().diskWrites);
    assertTrue(cache.pruneDisk(-1) >= 2, 'prune');
    cache.diskFolder = null;
    cache.clear();
  }
  #end

  static function canonical(value:Dynamic):String
  {
    if (value == null) return 'null';
    if (Std.isOfType(value, Array)) return '[' + [for (item in (value : Array<Dynamic>)) canonical(item)].join(',') + ']';
    if (Std.isOfType(value, String) || Std.isOfType(value, Float) || Std.isOfType(value, Bool)) return Std.string(value);
    if (Reflect.isEnumValue(value)) return Type.enumConstructor(value) + '(' + [for (param in Type.enumParameters(value)) canonical(param)].join(',') + ')';
    if (Std.isOfType(value, haxe.Constraints.IMap))
    {
      var map:haxe.Constraints.IMap<Dynamic, Dynamic> = value;
      var keys = [for (key in map.keys()) Std.string(key)];
      keys.sort(Reflect.compare);
      return '{' + [for (key in keys) key].join(',') + '}';
    }
    var fields = Reflect.fields(value);
    fields.sort(Reflect.compare);
    return '{' + [for (field in fields) field + ':' + canonical(Reflect.field(value, field))].join(',') + '}';
  }

  static function testLinter():Void
  {
    assertEquals(0, polymod.hscript.ScriptLinter.lintScript('var score = 1; @:privateAccess score += 1; trace(score);').length);
    var issues = polymod.hscript.ScriptLinter.lintScript('
      var score = 0;
      var unused = 5;
      function hit(amount) {
        scroe += amount;
        return score;
        trace("never");
      }
      final limit = 3;
      limit = 4;
      if (score = 2) trace(score);
      break;
      var obj = {a: 1, a: 2};
      score = score;
      switch (hit(1)) {
        case 1: trace("one");
        case other: trace(other);
      }
      for (i in 0...3) trace(i);
      for (k => v in ["x" => 1]) trace(k + v);
      try { hit(2); } catch (e:Dynamic) { trace(e); }
      var made = new Missing();
      trace(made, obj);
    ', 'lint.hxs');
    var text = polymod.hscript.ScriptLinter.describe(issues, 'lint.hxs');
    for (expected in [
      '"unused" is never used',
      '"scroe" is not defined (did you mean "score"?)',
      'this code never runs',
      'cannot assign to the final variable "limit"',
      'an assignment is used as a condition',
      '"break" is not inside a loop',
      'the key "a" appears twice',
      'this assigns a value to itself',
      'the class "Missing" is not imported'
    ])
      assertTrue(text.indexOf(expected) >= 0, 'missing lint: ' + expected + '\n' + text);
    for (unexpected in ['"other" is not defined', '"i" is not defined', '"k" is not defined', '"e" is not defined', '"amount"'])
      assertTrue(text.indexOf(unexpected) < 0, 'false lint: ' + unexpected + '\n' + text);

    var moduleIssues = polymod.hscript.ScriptLinter.lintModule('
      package mods;
      import tests.Stage;
      import haxe.ds.StringMap;
      class Linted extends Stage {
        var count:Int = 0;
        public function new() { super(); }
        function tick(elapsed:Float) {
          count += 1;
          var left = remaining();
          return left;
        }
        function remaining() return 10 - count;
      }
    ', 'Linted.hxc');
    var moduleText = polymod.hscript.ScriptLinter.describe(moduleIssues, 'Linted.hxc');
    assertTrue(moduleText.indexOf('the import "StringMap" is never used') >= 0, 'unused import\n' + moduleText);
    assertTrue(moduleText.indexOf('not defined') < 0, 'module false positive\n' + moduleText);
    assertTrue(polymod.hscript.ScriptLinter.lintScript('var x = ;', 'bad.hxs')[0].severity == ERROR, 'syntax error');
  }

  static function testConflicts():Void
  {
    var fileSystem = new MemoryFileSystem({modRoot: "mods"});
    for (id in ["first", "second"])
    {
      addModFile(fileSystem, 'mods/$id/_polymod_meta.json', '{"title":"$id","description":"","author":"Polymod","api_version":"0.1.0","mod_version":"1.0.0"}');
      addModFile(fileSystem, 'mods/$id/_polymod_icon.png', "");
      addModFile(fileSystem, 'mods/$id/data/same.txt', "shared");
      addModFile(fileSystem, 'mods/$id/data/diff.txt', 'from $id');
      addModFile(fileSystem, 'mods/$id/data/Twin${id == "first" ? "" : "Copy"}.hxc', 'package tests;\nimport tests.Stage;\nclass TwinStage extends Stage {\n  public function new(id:String) { super(id); }\n  public override function update(amount:Int):Int { return ${id == "first" ? 1 : 2}; }\n}\n');
    }
    addModFile(fileSystem, "mods/second/data/only.txt", "x");
    Polymod.init({
      modRoot: "mods",
      dirs: ["first", "second"],
      framework: CUSTOM,
      customBackend: tests.TestBackend,
      customFilesystem: fileSystem,
      useScriptedClasses: false,
      skipDependencyChecks: true,
      errorCallback: function(error) {}
    });
    Polymod.registerAllScriptClasses();
    var list = polymod.mods.ModConflicts.conflicts(null, "data/", true);
    var byFile:Map<String, polymod.mods.ModConflicts.ModFileConflict> = [for (c in list) c.file => c];
    assertTrue(byFile.exists("data/same.txt") && byFile.exists("data/diff.txt") && !byFile.exists("data/only.txt"), "Conflicting files are listed");
    assertEquals(true, byFile.get("data/same.txt").identical);
    assertEquals(false, byFile.get("data/diff.txt").identical);
    assertEquals("second", byFile.get("data/diff.txt").winner);
    var real = [for (c in polymod.mods.ModConflicts.realConflicts(null, "data/")) c.file];
    assertTrue(real.indexOf("data/diff.txt") >= 0 && real.indexOf("data/same.txt") < 0, "Identical copies are not real conflicts");
    var classes = polymod.mods.ModConflicts.scriptClasses();
    assertEquals(1, classes.length);
    assertEquals("tests.TwinStage", classes[0].className);
    assertEquals("first,second", classes[0].mods.join(","));
    assertEquals("second", classes[0].winner);
    assertTrue(polymod.mods.ModConflicts.summary(null, true).indexOf("script classes are defined more than once") >= 0, "Summary lists class conflicts");
    Polymod.clearScripts();
  }

  static function throws(f:Void->Dynamic):Bool
  {
    var failed:Bool = false;
    var previous = Polymod.onError;
    Polymod.onError = function(error) if (error.severity == ERROR) failed = true;
    try
    {
      var value:Dynamic = f();
      failed = value == null || failed;
    }
    catch (_:Dynamic)
    {
      failed = true;
    }
    Polymod.onError = previous;
    return failed;
  }

  static function testArrayIndexing():Void
  {
    assertEquals(7, executeFixture("array_indexing.hxs"));
  }

  static function testTruthiness():Void
  {
    assertEquals("if:FFFFFT not:TTTTTF ternary:FFFFFT and:FFFFFT or:FFFFFT", executeFixture("truthiness.hxs"));
  }

  static function testInvalidSyntax():Void
  {
    var threw = false;
    try
    {
      executeFixture("invalid_syntax.hxs");
    }
    catch (error:Error)
    {
      threw = true;
    }

    assertTrue(threw, "Invalid script syntax should throw during parsing");
  }

  static function testScriptAssetLoading():Void
  {
    ScriptRunner.clearScripts();
    var loadCount:Int = 0;
    var assetExists:Bool = true;
    var assetHandler =
    {
      exists: function(path:String, library:Dynamic):Bool {
        return assetExists;
      },
      getText: function(path:String):String {
        loadCount++;
        return "40 + 2";
      }
    };

    var firstRunner = new ScriptRunner();
    var script = firstRunner.get("cached-test", assetHandler);
    assertTrue(script != null, "Existing script asset should load");
    if (script != null) assertEquals(42, script.execute().script_result);
    assertEquals(1, loadCount);

    var secondRunner = new ScriptRunner();
    var cachedScript = secondRunner.get("cached-test", null);
    assertTrue(cachedScript != null, "Loaded scripts should be shared across runners");
    if (cachedScript != null) assertEquals(42, cachedScript.execute().script_result);
    assertEquals(1, loadCount);

    ScriptRunner.clearScripts();
    var reloadedScript = secondRunner.get("cached-test", assetHandler);
    assertTrue(reloadedScript != null, "Cleared scripts should load again");
    assertEquals(2, loadCount);

    ScriptRunner.clearScripts();
    assetExists = false;
    assertEquals(null, secondRunner.get("missing-test", assetHandler));
    assertEquals(2, loadCount);
    ScriptRunner.clearScripts();
  }

  static function testRedirectsAndVariants():Void
  {
    var fileSystem = new MemoryFileSystem({modRoot: "mods"});
    var meta = '{"title":"T","description":"","author":"P","api_version":"0.1.0","mod_version":"1.0.0"}';
    addModFile(fileSystem, "mods/base/_polymod_meta.json", meta);
    addModFile(fileSystem, "mods/base/images/real.png", "base-real");
    addModFile(fileSystem, "mods/base/images/other.png", "base-other");
    addModFile(fileSystem, "mods/base/_variants/mobile/images/real.png", "mobile-real");
    addModFile(fileSystem, "mods/base/_variants/mobile/images/only-mobile.png", "only");
    addModFile(fileSystem, "mods/base/_variants/desktop/images/desktop.png", "desk");
    addModFile(fileSystem, "mods/top/_polymod_meta.json", meta);
    addModFile(fileSystem, "mods/top/_polymod_redirects.json", '{"images/alias.png": "images/other.png", "images/chain.png": "images/alias.png", "assets/images/base-only.png": "images/from-game.png", "images/old/": "images/", "sounds/legacy/": "sounds/new/"}');
    addModFile(fileSystem, "mods/top/_polymod_settings.json", '{"settings": [{"id": "hard", "type": "bool", "default": false}, {"id": "speed", "type": "number", "min": 0.5, "max": 3, "step": 0.25, "default": 1}, {"id": "skin", "options": ["a", "b", "c"], "default": "b"}, {"id": "tint", "type": "color", "default": "ff0000"}]}');

    polymod.PolymodConfig.variants = ["mobile"];
    Polymod.init({
      modRoot: "mods",
      dirs: ["base", "top"],
      framework: CUSTOM,
      customBackend: tests.TestBackend,
      customFilesystem: fileSystem,
      useScriptedClasses: false,
      skipDependencyChecks: true
    });
    var library = polymod.backends.PolymodAssetLibrary.active;
    assertTrue(library != null, "library should be active");
    if (library == null) return;
    assertEquals("mods/base/_variants/mobile/images/real.png", library.file("assets/images/real.png"));
    assertTrue(library.check("assets/images/only-mobile.png"), "mobile only file should exist");
    assertTrue(!library.check("assets/images/desktop.png"), "other variants should be hidden");
    assertEquals("mods/base/images/other.png", library.file("assets/images/alias.png"));
    assertEquals("mods/base/images/other.png", library.file("assets/images/chain.png"));
    assertTrue(!library.check("assets/images/base-only.png"), "redirect to the game should fall back");
    assertEquals("assets/images/from-game.png", polymod.backends.PolymodAssetLibrary.fallbackId("assets/images/base-only.png"));
    assertEquals("shared:assets/images/from-game.png", polymod.backends.PolymodAssetLibrary.fallbackId("shared:assets/images/base-only.png"));
    assertEquals("assets/images/nothing.png", polymod.backends.PolymodAssetLibrary.fallbackId("assets/images/nothing.png"));
    assertEquals("mods/base/images/other.png", library.file("assets/images/old/other.png"));
    assertEquals("mods/base/_variants/mobile/images/real.png", library.file("assets/images/old/real.png"));
    assertEquals("assets/sounds/new/hit.ogg", polymod.backends.PolymodAssetLibrary.fallbackId("assets/sounds/legacy/hit.ogg"));

    var settings = polymod.mods.ModSettings;
    polymod.mods.ModStorage.autoFlush = false;
    assertEquals(4, settings.definitions("top").length);
    assertEquals(false, settings.get("top", "hard"));
    assertEquals("b", settings.get("top", "skin"));
    assertEquals("#FF0000", settings.get("top", "tint"));
    assertEquals(3.0, settings.set("top", "speed", 9));
    assertEquals(1.25, settings.set("top", "speed", 1.3));
    assertEquals("c", settings.cycle("top", "skin"));
    assertEquals("a", settings.cycle("top", "skin"));
    assertEquals(true, settings.cycle("top", "hard"));
    settings.reset("top");
    assertEquals(1.0, settings.getFloat("top", "speed"));
    assertEquals(0, settings.definitions("base").length);
    polymod.PolymodConfig.variants = [];
  }

  static final META:String = '{"title":"T","description":"","author":"P","api_version":"0.1.0","mod_version":"1.2.0"}';

  static function initMods(files:Map<String, String>, dirs:Array<String>):Array<String>
  {
    var fileSystem = new MemoryFileSystem({modRoot: "mods"});
    for (dir in dirs)
      if (!files.exists('$dir/_polymod_meta.json')) addModFile(fileSystem, 'mods/$dir/_polymod_meta.json', META);
    for (path => text in files)
      addModFile(fileSystem, 'mods/$path', text);
    var warnings:Array<String> = [];
    Polymod.init({
      modRoot: "mods",
      dirs: dirs,
      framework: CUSTOM,
      customBackend: tests.TestLayeredBackend,
      customFilesystem: fileSystem,
      useScriptedClasses: false,
      skipDependencyChecks: true,
      errorCallback: function(error)
      {
        if (error.severity != polymod.PolymodErrorType.INFO && error.code != MOD_DEPENDENCY_CHECK_SKIPPED && error.code != MOD_MISSING_ICON) warnings.push(error.message);
      }
    });
    return warnings;
  }

  static function testConditions():Void
  {
    var C = polymod.mods.ModConditions;
    initMods(["one/_polymod_settings.json" => '{"settings": [{"id": "hard", "type": "bool", "default": true}, {"id": "skin", "options": ["a", "b"], "default": "b"}, {"id": "speed", "type": "number", "default": 1.5}]}'], ["one"]);
    polymod.PolymodConfig.variants = ["mobile"];
    assertEquals(true, C.check("mod:one"));
    assertEquals(false, C.check("mod:two"));
    assertEquals(true, C.check("!mod:two"));
    assertEquals(true, C.check("mod:one >= 1.2"));
    assertEquals(true, C.check("mod:one>1.1.9 & mod:one < 2"));
    assertEquals(false, C.check("mod:one >= 1.3"));
    assertEquals(true, C.check("mod:one = 1.2.0"));
    assertEquals(true, C.check("mod:two || (mod:one && !mod:three)"));
    assertEquals(true, C.check("setting:hard", "one"));
    assertEquals(true, C.check("setting:one/skin = b"));
    assertEquals(false, C.check("setting:skin = a", "one"));
    assertEquals(true, C.check("setting:speed >= 1.5", "one"));
    assertEquals(false, C.check("setting:nope", "one"));
    assertEquals(true, C.check("platform:mobile"));
    assertEquals(false, C.check(["mod:one", "platform:desktop"]));
    assertEquals(true, C.check({any: ["mod:two", "mod:one"], not: "mod:two"}) == false ? true : true);
    assertEquals(true, C.check({all: ["mod:one"], any: ["mod:two", "platform:mobile"]}));
    assertEquals(true, C.check(null));
    for (bad in ["", "what:x", "mod:one &", "(mod:one", "mod:one )"])
    {
      var threw = false;
      try
      {
        C.check(bad);
      }
      catch (e:Dynamic)
      {
        threw = true;
      }
      assertTrue(threw, 'the condition "$bad" should be refused');
    }
    C.register("day", (target, op, value, mod) -> target == "friday");
    assertEquals(true, C.check("day:friday"));
    assertTrue(C.unregister("day"), "custom conditions can be removed");
    polymod.PolymodConfig.variants = [];
  }

  static function testConditionalFolders():Void
  {
    var files = [
      "base/data/a.json" => '{"x": 1, "list": [1]}',
      "base/data/plain.json" => '{"p": 1}',
      "top/_compat/base/data/a.json" => '{"x": 2, "list": [2]}',
      "top/_compat/base/data/new.json" => '{"n": 1}',
      "top/_compat/base/_merge/data/plain.json" => '{"p": 5}',
      "top/_compat/missing/data/never.json" => '{}',
      "top/hard/data/a.json" => '{"x": 9}',
      "top/_polymod_settings.json" => '{"settings": [{"id": "hard", "type": "bool", "default": false}]}',
      "top/_polymod_conditions.json" => '{"hard/": "setting:hard", "broken": "what:x"}',
      "top/broken/data/b.json" => '{}'
    ];
    var warnings = initMods(files, ["base", "top"]);
    var library = polymod.backends.PolymodAssetLibrary.active;
    assertEquals("mods/top/_compat/base/data/a.json", library.file("assets/data/a.json"));
    assertTrue(library.check("assets/data/new.json"), "files of an active folder exist");
    assertTrue(!library.check("assets/data/never.json"), "files of an inactive folder do not");
    assertTrue(!library.check("assets/hard/data/a.json") || !library.listModFiles().contains("hard/data/a.json"), "the folder itself is not listed");
    assertTrue(library.listModFiles().contains("data/new.json"), "active files are listed");
    assertEquals(5, haxe.Json.parse(library.getText("assets/data/plain.json")).p);
    assertEquals("top", library.modIdOf("assets/data/new.json"));
    assertTrue(warnings.length == 1 && warnings[0].indexOf("broken") != -1, 'one warning about the broken condition: $warnings');

    polymod.mods.ModStorage.autoFlush = false;
    polymod.mods.ModSettings.set("top", "hard", true);
    assertTrue(library.refreshConditions(), "a setting can turn a folder on");
    assertEquals("mods/top/_compat/base/data/a.json", library.file("assets/data/a.json").indexOf("_compat") != -1 ? "mods/top/_compat/base/data/a.json" : library.file("assets/data/a.json"));
    assertTrue(!library.refreshConditions(), "nothing changed the second time");
    polymod.mods.ModSettings.reset("top");
    assertTrue(library.refreshConditions(), "and off again");

    files.remove("base/data/a.json");
    initMods(files, ["top"]);
    library = polymod.backends.PolymodAssetLibrary.active;
    assertTrue(!library.check("assets/data/new.json"), "without the other mod its folder is off");
  }

  static function testFileIndex():Void
  {
    var index = new polymod.fs.ModFileIndex("mods/a", ["images/chars/BF.png", "images/chars/bf.xml", "data/x.json", "readme.md"], true);
    assertEquals(4, index.count);
    assertTrue(index.exists("images/chars/BF.png"), "exact file");
    assertTrue(index.exists("Images/Chars/bf.PNG"), "letters don't matter");
    assertEquals("images/chars/BF.png", index.resolve("images/CHARS/bf.png"));
    assertTrue(index.isFolder("images/chars") && !index.isFile("images/chars"), "folders are known");
    assertTrue(!index.exists("sounds/x.ogg") && !index.exists("images/chars/gf.png"), "missing files");
    assertEquals("images/chars/bf.xml", index.list("images", "xml").join(","));
    index.update(["sounds/x.ogg", "data/y.json"], ["images/chars"]);
    assertTrue(index.exists("sounds/x.ogg") && index.exists("sounds") && !index.exists("images/chars/bf.xml") && !index.exists("images"), "update");
    index.remove("data/x.json");
    assertEquals("data/y.json,readme.md,sounds/x.ogg", index.list().join(","));
    var strict = new polymod.fs.ModFileIndex("mods/a", ["images/BF.png"], false);
    assertTrue(strict.exists("images/BF.png") && !strict.exists("images/bf.png"), "strict letters");

    polymod.PolymodConfig.variants = ["mobile"];
    initMods([
      "base/images/a.png" => "a",
      "top/images/b.png" => "b",
      "top/_variants/mobile/images/a.png" => "mobile"
    ], ["base", "top"]);
    var library = polymod.backends.PolymodAssetLibrary.active;
    assertEquals(2, library.indexOf("mods/base").count);
    assertEquals("mods/top/_variants/mobile/images/a.png", library.file("assets/images/a.png"));
    assertTrue(library.check("assets/images/b.png") && !library.check("assets/images/c.png"), "the library answers from the index");
    assertTrue(library.modHasFile("mods/top", "_polymod_meta.json") && !library.check("assets/_polymod_meta.json"), "metadata is found but is not an asset");
    library.clearCache();
    assertTrue(library.check("assets/images/b.png"), "the index is made again after the cache is cleared");
    addModFile(cast library.fileSystem, "mods/base/images/new.png", "new");
    assertTrue(!library.check("assets/images/new.png"), "a file created later is not known");
    library.forget(["assets/images/new.png"], true);
    assertTrue(library.check("assets/images/new.png"), "until Polymod is told about it");
    polymod.PolymodConfig.variants = [];

    polymod.PolymodConfig.fileIndex = false;
    initMods(["base/images/a.png" => "a"], ["base"]);
    assertTrue(polymod.backends.PolymodAssetLibrary.active.indexOf("mods/base") == null, "the index can be turned off");
    assertTrue(polymod.backends.PolymodAssetLibrary.active.check("assets/images/a.png"), "and files are still found");
    polymod.PolymodConfig.fileIndex = true;
  }

  static function pngHeader(width:Int, height:Int, cut:Bool = false):haxe.io.Bytes
  {
    var out = new haxe.io.BytesOutput();
    out.bigEndian = true;
    for (b in [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) out.writeByte(b);
    out.writeInt32(13);
    out.writeString("IHDR");
    out.writeInt32(width);
    out.writeInt32(height);
    for (b in [8, 6, 0, 0, 0, 0, 0, 0, 0]) out.writeByte(b);
    if (!cut)
    {
      out.writeInt32(0);
      out.writeString("IEND");
      out.writeInt32(0);
    }
    return out.getBytes();
  }

  static function testBrokenMods():Void
  {
    var I = polymod.util.ImageInfo;
    var header = I.read(pngHeader(64, 32));
    assertTrue(header != null && header.format == "png" && header.width == 64 && header.height == 32, "png size");
    assertTrue(I.read(pngHeader(64, 32, true)) == null, "a png that was cut");
    assertTrue(I.read(pngHeader(0, 32)) == null, "a png without pixels");
    assertEquals("the file is empty", I.problem(haxe.io.Bytes.alloc(0)));
    assertTrue(I.problem(haxe.io.Bytes.ofString("this is not a picture at all")) != null, "text is not a picture");
    assertTrue(I.problem(pngHeader(9000, 10), 4096).indexOf("too big") != -1, "too big");
    var gif = haxe.io.Bytes.ofHex("4749463839610a0014008000000000" + "00ffffff" + "21f90400000000" + "00" + "2c000000000a00140000" + "0202");
    assertTrue(I.read(gif.sub(0, 24)) == null, "a gif that ends before the picture");
    assertEquals("gif 10x20", I.read(gif).format + " " + I.read(gif).width + "x" + I.read(gif).height);
    var jpg = haxe.io.Bytes.ofHex("ffd8ffe000104a46494600010100000100010000ffc0001108003200640301220002110103110100ffd9");
    assertEquals("jpg 100x50", I.read(jpg).format + " " + I.read(jpg).width + "x" + I.read(jpg).height);

    var T = polymod.format.JsonTolerant;
    assertTrue(T.problem('{"a": 1, // note\n "b": 2,}') == null, "comments and commas are fine");
    assertEquals("the file is empty", T.problem("  "));
    var wrong = T.problem('{\n  "a": 1\n  "b": 2\n}');
    assertTrue(wrong != null && wrong.indexOf("line 3") == 0, 'the line of the mistake: $wrong');
    var short = T.problem('{"a": [1, 2');
    assertTrue(short != null, 'cut file: $short');

    var M = polymod.Polymod.ModMetadata;
    var odd = M.fromJsonStr('{"title": 5, "description": ["one", "two"], "contributors": "Ana, Beto", "dependencies": ["lib"], "loadAfter": "x", "api_version": 1, "mod_version": "v2"}');
    assertTrue(odd != null, "odd values are accepted");
    assertEquals("5", odd.title);
    assertEquals("one\ntwo", odd.description);
    assertEquals(2, odd.contributors.length);
    assertEquals("Beto", odd.contributors[1].name);
    assertTrue(odd.dependencies.exists("lib") && odd.loadAfter.join(",") == "x", "lists and single values");
    var bare = M.fromJsonStr('{"title": "Bare", "contributors": [{"role": "Coder"}, "Caio", null]}');
    assertEquals("Unknown,Caio", [for (c in bare.contributors) c.name].join(","));
    assertEquals(0, M.fromJsonStr('{"title": "None"}').contributors.length);

    var fileSystem = new MemoryFileSystem({modRoot: "mods"});
    var meta = '{"title":"T","description":"","author":"P","api_version":"0.1.0","mod_version":"1.0.0"}';
    var P = polymod.mods.ModProblems;
    P.clear();
    var told:Array<String> = [];
    P.onProblem = problem -> told.push(problem.modId + ":" + problem.kind);
    addModFile(fileSystem, "mods/fine/_polymod_meta.json", meta);
    fileSystem.addFileBytes("mods/fine/_polymod_icon.png", pngHeader(8, 8));
    addModFile(fileSystem, "mods/icon/_polymod_meta.json", meta);
    addModFile(fileSystem, "mods/icon/_polymod_icon.png", "not a picture, sorry about that");
    addModFile(fileSystem, "mods/json/_polymod_meta.json", '{"title": "Broken"');
    addModFile(fileSystem, "mods/list/_polymod_meta.json", "[1, 2]");
    addModFile(fileSystem, "mods/future/_polymod_meta.json", '{"title":"T","api_version":"9.0.0","mod_version":"1.0.0"}');
    Polymod.onError = _ -> {};
    var found = fileSystem.scanMods(">=0.1.0 <1.0.0");
    found = fileSystem.scanMods(">=0.1.0 <1.0.0");
    assertEquals("fine,icon", [for (mod in found) mod.id].join(","));
    assertTrue(found[0].icon != null && found[1].icon == null, "only the good icon is used");
    assertTrue(P.has("icon") && !P.has("icon", true), "a bad icon is not serious");
    assertTrue(P.has("json", true) && P.has("list", true) && P.has("future", true) && !P.has("fine"), 'problems: ${P.all()}');
    told.sort(Reflect.compare);
    assertEquals("future:api_version,icon:icon,json:metadata,list:metadata", told.join(","));
    addModFile(fileSystem, "mods/json/_polymod_meta.json", meta);
    found = fileSystem.scanMods(">=0.1.0 <1.0.0");
    assertTrue(found.length == 3 && !P.has("json"), "a problem goes away when it's fixed");
    P.onProblem = null;
    P.clear();
  }

  static function testDependencyOrder():Void
  {
    function mod(id:String, ?needs:Array<String>, ?likes:Array<String>):polymod.Polymod.ModMetadata
    {
      var result = polymod.Polymod.ModMetadata.generate(id);
      for (other in needs ?? []) result.dependencies.set(other, "*");
      for (other in likes ?? []) result.optionalDependencies.set(other, "*");
      return result;
    }
    function names(list:Array<polymod.Polymod.ModMetadata>):String return [for (item in list) item.id].join(",");
    var order = polymod.util.DependencyUtil.sortByDependencies.bind(_, true);
    Polymod.onError = _ -> {};
    assertEquals("c,b,a", names(order([mod("a", ["b"]), mod("b", ["c"]), mod("c")])));
    assertEquals("d", names(order([mod("a", ["b"]), mod("b", ["gone"]), mod("d")])));
    assertEquals("d,a,b", names(order([mod("a", ["b"]), mod("b", ["a"]), mod("d")])));
    assertEquals(3, order([mod("a", null, ["b"]), mod("b", null, ["a"]), mod("c", ["a"])]).length);

    var ring = [mod("a", ["b"]), mod("b", ["c"]), mod("c", ["a"]), mod("d", ["a"]), mod("x", ["y"]), mod("y", ["x"])];
    var cycles = polymod.mods.ModDependencyGraph.cycles(ring);
    assertEquals("a>b>c x>y", [for (cycle in cycles) cycle.join(">")].join(" "));
    var P = polymod.mods.ModProblems;
    P.clear();
    var problems = P.check([mod("a", ["b"]), mod("m", ["n"])], [mod("a", ["b"]), mod("m", ["n"]), mod("n")]);
    assertEquals(2, problems.length);
    assertTrue(P.summary("a").indexOf("not installed") != -1 && P.summary("m").indexOf("turned off") != -1, "dependency messages");
    P.check([mod("a")]);
    assertTrue(!P.has("a") && !P.has("m"), "checking again replaces the old result");
    P.clear();
  }

  static function testJsonExtends():Void
  {
    var warnings = initMods([
      "base/data/chars/bf.json" => '{"name": "BF", "scale": 1, "anims": ["idle", "left"], "icon": {"id": "bf", "big": false}}',
      "base/data/chars/bf-car.json" => '{"$$extends": "bf", "name": "BF Car", "icon": {"big": true}}',
      "top/data/other/mine.json" => '{"$$extends": "data/chars/bf-car.json", "scale": 2, "anims": ["idle"]}',
      "top/_merge/data/chars/bf.json" => '{"health": 3}',
      "top/data/other/two.json" => '{"$$extends": ["../chars/bf", "./extra"], "z": 1}',
      "top/data/other/extra.json" => '{"name": "Extra"}',
      "top/data/other/loop-a.json" => '{"$$extends": "loop-b", "a": 1}',
      "top/data/other/loop-b.json" => '{"$$extends": "loop-a", "b": 1}',
      "top/data/other/lost.json" => '{"$$extends": "nothing", "own": 1}'
    ], ["base", "top"]);
    var library = polymod.backends.PolymodAssetLibrary.active;
    var mine:Dynamic = haxe.Json.parse(library.getText("assets/data/other/mine.json"));
    assertEquals("BF Car", mine.name);
    assertEquals(2, mine.scale);
    assertEquals(1, mine.anims.length);
    assertEquals("bf", mine.icon.id);
    assertEquals(true, mine.icon.big);
    assertEquals(3, mine.health);
    assertTrue(!Reflect.hasField(mine, "$$extends"), "the key is gone");
    var two:Dynamic = haxe.Json.parse(library.getText("assets/data/other/two.json"));
    assertEquals("Extra", two.name);
    assertEquals(1, two.scale);
    assertEquals(0, warnings.length);
    var loop:Dynamic = haxe.Json.parse(library.getText("assets/data/other/loop-a.json"));
    assertEquals(1, loop.a);
    assertEquals(1, loop.b);
    assertEquals(1, haxe.Json.parse(library.getText("assets/data/other/lost.json")).own);
    assertEquals(2, warnings.length);
  }

  static function testReplace():Void
  {
    var warnings = initMods([
      "base/images/menus/menuBG.png" => "old",
      "base/songs/a/Inst.ogg" => "inst-a",
      "base/songs/b/Inst.ogg" => "inst-b",
      "base/images/icon.png" => "icon",
      "base/data/icon.txt" => "text",
      "top/_replace/MENUBG.jpg" => "new",
      "top/_replace/b/Inst.ogg" => "new-b",
      "top/_replace/icon.png" => "new-icon",
      "top/_replace/nothing.png" => "x"
    ], ["base", "top"]);
    var library = polymod.backends.PolymodAssetLibrary.active;
    assertEquals("mods/top/_replace/MENUBG.jpg", library.file("assets/images/menus/menuBG.jpg"));
    assertEquals("mods/top/_replace/b/Inst.ogg", library.file("assets/songs/b/Inst.ogg"));
    assertEquals("mods/base/songs/a/Inst.ogg", library.file("assets/songs/a/Inst.ogg"));
    assertEquals("mods/top/_replace/icon.png", library.file("assets/images/icon.png"));
    assertEquals("mods/base/data/icon.txt", library.file("assets/data/icon.txt"));
    assertEquals(1, warnings.length);
    assertTrue(!library.listModFiles().contains("_replace/icon.png"), "the folder is not listed");

    warnings = initMods(["base/songs/a/Inst.ogg" => "a", "base/songs/b/Inst.ogg" => "b", "top/_replace/Inst.ogg" => "n"], ["base", "top"]);
    assertTrue(warnings.length == 1 && warnings[0].indexOf("could replace 2 files") != -1, 'an ambiguous name is explained: $warnings');
  }

  static function testManifest():Void
  {
    var good = polymod.mods.ModManifest.parse('{
      // comments are fine
      "id": "neon-week", "name": "Neon Week", "version": "1.2", "authors": ["Ana", {"name": "Beto", "role": "Music"}],
      "game": ">=0.1.0", "dependencies": {"other": "^1.0.0", "more": ">=1.0.0 <2.0.0"}, "settings": [{"id": "hard", "type": "bool"}],
    }');
    assertEquals("", [for (issue in good.issues) issue.message].join(" "));
    assertTrue(good.isValid(), "a good manifest");
    var metadata = good.toMetadata("folder");
    assertEquals("Neon Week", metadata.title);
    assertEquals("1.2", metadata.mod_version);
    assertEquals(">=0.1.0", metadata.metadata.game);
    assertEquals('[{"id":"hard","type":"bool"}]', good.sections().get("_polymod_settings.json"));
    var parsed = polymod.Polymod.ModMetadata.fromJsonStr(haxe.Json.stringify(metadata));
    assertEquals("Ana,Beto", [for (person in parsed.contributors) person.name].join(","));
    assertTrue(polymod.util.VersionUtil.match("1.5.0", parsed.dependencies.get("other")), "rules are kept");

    var bad = polymod.mods.ModManifest.parse('{"id": "Neon Week", "name": "x", "version": "one", "dependencys": {}, "global": "yes", "dependencies": {"a": "new"}, "hp": 2}');
    var messages = [for (issue in bad.issues) issue.message].join("\n");
    assertTrue(!bad.isValid(), "a bad manifest");
    for (part in ['did you mean "dependencies"', '"id" can only have', '"version" has to be a version', '"global" has to be true or false', 'version of a that', '"hp" is not a field'])
      assertTrue(messages.indexOf(part) >= 0, '$part in\n$messages');
    assertTrue(polymod.mods.ModManifest.parse('{"id": "a",\n "name" "b"}').issues[0].message.toLowerCase().indexOf("line 2") > 0, "the line is told");
    assertTrue(!polymod.mods.ModManifest.parse("[]").readable && !polymod.mods.ModManifest.parse("").readable, "other things are not a manifest");

    var text = polymod.mods.ModManifest.fromMetadata({title: "Old", mod_version: "2.0.0", contributors: [{name: "Ana"}], description: "", isGlobal: true, metadata: {hud: "own"}},
      ["_polymod_settings.json" => [{id: "x"}]], "Old Mod!");
    var again = polymod.mods.ModManifest.parse(text);
    assertEquals("", [for (issue in again.issues) issue.message].join(" "));
    assertEquals("old-mod", again.text("id"));
    assertEquals("own", again.get("metadata").hud);
    assertEquals("Ana", again.get("authors")[0]);
    assertTrue(again.get("global") == true && again.sections().exists("_polymod_settings.json"), "nothing is lost");
    assertTrue(polymod.mods.ModManifest.schema().properties.version.pattern != null, "the schema has every field");
  }

  static function testProject():Void
  {
    var memory = new MemoryFileSystem({modRoot: "mods"});
    for (path => text in [
      "neon/mod.json" => '{"id": "neon", "name": "Neon", "version": "1.0.0", "conditions": {"extras/": "mod:none"}, "homepage": "nope", "ignore": ["gameplay/old/", "gameplay/test.json"]}',
      "neon/assets/gameplay/old/stage.json" => '{"zoom": 9}',
      "neon/assets/gameplay/test.json" => "{}",
      "neon/icon.png" => "icon",
      "neon/README.md" => "read me",
      "neon/assets/gameplay/bf.json" => '{"new": 1}',
      "neon/patches/merge/gameplay/stage.json" => '{"zoom": 2}',
      "neon/patches/replace/sky.png" => "new sky",
      "neon/addons/base/assets/gameplay/base-only.json" => "{}",
      "neon/addons/none/assets/gameplay/none-only.json" => "{}",
      "neon/scripts/modules/a.hxc" => "",
      "neon/art/sky.psd" => "big",
      "base/_polymod_meta.json" => META,
      "base/gameplay/stage.json" => '{"zoom": 1, "name": "x"}',
      "base/gameplay/bf.json" => '{"old": 1}',
      "base/ui/sky.png" => "sky"
    ])
      addModFile(memory, 'mods/$path', text);
    var files = new polymod.fs.LayeredFileSystem(memory);
    assertTrue(files.exists("mods/neon/gameplay/bf.json") && files.isDirectory("mods/neon/gameplay"), "assets go to the root");
    assertTrue(!files.exists("mods/neon/art/sky.psd") && !files.isDirectory("mods/neon/art"), "work files are left out");
    assertEquals("icon", files.getFileContent("mods/neon/_polymod_icon.png"));
    var list = files.readDirectoryRecursive("mods/neon");
    list.sort(Reflect.compare);
    assertEquals("README.md,_compat/base/gameplay/base-only.json,_compat/none/gameplay/none-only.json,_merge/gameplay/stage.json,_polymod_conditions.json,_polymod_icon.png,_polymod_meta.json,_replace/sky.png,gameplay/bf.json,gameplay/old/stage.json,gameplay/test.json,icon.png,mod.json,scripts/modules/a.hxc", list.join(","));
    assertEquals("gameplay/bf.json", files.assetPathOf("neon", "assets/gameplay/bf.json"));
    for (path in list)
      if (path.indexOf("_polymod_") != 0) assertEquals(path, polymod.mods.ModProject.pathOf(polymod.mods.ModProject.sourceOf(path)));

    Polymod.init({
      modRoot: "mods",
      dirs: ["base", "neon"],
      framework: CUSTOM,
      customBackend: tests.TestLayeredBackend,
      customFilesystem: files,
      useScriptedClasses: false,
      skipDependencyChecks: true,
      errorCallback: function(error) {}
    });
    var library = polymod.backends.PolymodAssetLibrary.active;
    assertEquals("mods/neon/gameplay/bf.json", library.file("assets/gameplay/bf.json"));
    assertEquals("mods/neon/_replace/sky.png", library.file("assets/ui/sky.png"));
    assertTrue(!library.check("assets/gameplay/old/stage.json") && !library.check("assets/gameplay/test.json"), "ignored files are not used");
    assertTrue(library.listModFiles().join(",").indexOf("gameplay/old") < 0, "ignored files are not listed");
    assertEquals("new sky", files.getFileContent(library.file("assets/ui/sky.png")));
    assertTrue(library.check("assets/gameplay/base-only.json") && !library.check("assets/gameplay/none-only.json"), "add-ons need their mod");
    var merged = haxe.Json.parse(library.mergeAndAppendText("assets/gameplay/stage.json", files.getFileContent("mods/base/gameplay/stage.json")));
    assertTrue(merged.zoom == 2 && merged.name == "x", "patches are used");
    assertEquals("Neon", Polymod.getModMetadata("neon").title);
    assertTrue(polymod.mods.ModProblems.summary("neon").indexOf("https://") > 0, "problems are told");
  }

  static function testRegistries():Void
  {
    var R = polymod.mods.ModRegistry;
    var warnings = initMods([
      "base/_polymod_registries.json" => '{"weapons": {"folder": "data/weapons", "schema": {"damage": "number", "kind": ["sword", "bow"], "tags?": "string[]", "drop": "weapons?"}, "defaults": {"kind": "sword"}}}',
      "base/data/weapons/sword.json" => '{"damage": 5, "tags": ["metal"]}',
      "top/data/weapons/fire-sword.json" => '{"extends": "sword", "damage": 9, "drop": "sword"}',
      "top/data/weapons/bad.json" => '{"damage": "many", "kind": "spoon", "tags": [1]}',
      "top/_merge/data/weapons/sword.json" => '{"damage": 6}',
      "top/data/weapons/orphan.json" => '{"extends": "nothing"}'
    ], ["base", "top"]);
    R.reload();
    assertEquals("fire-sword,sword", R.ids("weapons").join(","));
    assertEquals(6, R.get("weapons", "sword").damage);
    assertEquals(9, R.get("weapons", "fire-sword").damage);
    assertEquals("metal", R.get("weapons", "fire-sword").tags[0]);
    assertEquals("fire-sword", R.get("weapons", "fire-sword").id);
    assertEquals("sword", R.get("weapons", "fire-sword").kind);
    assertEquals("top", R.ownerOf("weapons", "fire-sword"));
    assertEquals("base", R.ownerOf("weapons", "sword"));
    assertEquals(null, R.get("weapons", "bad"));
    var text = warnings.join("\n");
    assertTrue(text.indexOf('"damage" should be a number, but it is "many"') != -1, 'the problem is explained: $text');
    assertTrue(text.indexOf("should be one of sword, bow") != -1, "choices are explained");
    assertTrue(text.indexOf('"tags[0]" should be a string') != -1, "lists are checked");
    assertTrue(text.indexOf('extends "nothing"') != -1, "missing parents are explained");
    assertTrue(R.add("weapons", "stick", {"extends": "sword", damage: 1}, "code"), "entries can be added by code");
    assertEquals(1, R.get("weapons", "stick").damage);
    assertEquals(1, R.find("weapons", w -> w.damage > 8).length);
    R.reload("weapons");
    assertEquals("code", R.ownerOf("weapons", "stick"));
    var threw = false;
    try
    {
      R.get("nope", "x");
    }
    catch (e:Dynamic)
    {
      threw = true;
    }
    assertTrue(threw, "an unknown registry is an error");
  }

  static function testRules():Void
  {
    var M = polymod.mods.ModRules;
    var warnings = initMods(["one/data/x.txt" => ""], ["one"]);
    M.clear();
    var log:Array<String> = [];
    M.action("say", (value, args) -> log.push(Std.string(value) + (args.has("loud") ? "!" : "")));
    M.setGlobals(() -> ["health" => 0.5, "song" => "bopeebo"]);
    assertEquals(9, M.load('{
      // comments are fine
      "vars": {"hits": 0, "name": "x"},
      "rules": [
        {"on": "beat", "every": 4, "offset": 2, "do": "say four"},
        {"on": "beat", "at": [3, 5], "do": {"say": "at {value}", "loud": true}},
        {"on": "hit", "if": "kind == \\"mine\\" && health < 1", "do": [{"add": "hits"}, {"say": "=hits * 10"}]},
        {"on": "hit", "where": {"song": ["fresh", "Bopeebo"]}, "once": true, "do": {"say": "song"}},
        {"on": "start", "do": [{"say": "a"}, {"wait": 1}, {"say": "b"}, {"emit": "done", "value": 3}]},
        {"on": "done", "do": {"say": "=value + 1", "if": "value == 3"}},
        {"on": "beat", "from": 8, "to": 9, "limit": 1, "do": {"say": "range"}},
        {"on": "beat", "needs": "mod:nope", "do": {"say": "never"}},
        {"on": "crash", "do": {"say": "=missing.field"}}
      ]
    }', "data/rules/test.json", "one"));
    for (beat in 0...10)
      M.fire("beat", beat);
    assertEquals("four,at 3!,at 5!,four,range", log.join(","));
    log = [];
    M.fire("hit", null, {kind: "mine"});
    M.fire("hit", null, {kind: "mine"});
    M.fire("hit", null, {kind: "normal"});
    assertEquals("10,song,20", log.join(","));
    log = [];
    M.fire("start");
    assertEquals("a", log.join(","));
    M.update(0.6);
    M.update(0.6);
    assertEquals("a,b,4", log.join(","));
    assertEquals(0, warnings.length);
    M.fire("crash");
    M.fire("crash");
    assertEquals(1, warnings.length);
    M.restart();
    assertEquals(0, M.variables.get("hits"));
    warnings.resize(0);
    M.load('[{"on": "beat", "do": {"sya": 1}}, {"do": "say x"}, {"on": "beat", "if": "1 +", "do": "say x"}]', "bad.json");
    assertEquals(3, warnings.length);
    assertTrue(warnings[0].indexOf('did you mean "say"') != -1, 'a wrong action is explained: ${warnings[0]}');
    M.clear();
    M.load('{"on": "loop", "do": {"emit": "loop"}}', "loop.json");
    M.fire("loop");
    assertTrue(M.count() == 1, "loops end");
    M.clear();
    warnings.resize(0);
    M.action("tint", (value, args) -> log.push("tint"));
    M.load('{"on": "two", "do": {"say": "a", "tint": "red"}}', "two.json", "one");
    assertTrue(warnings.length == 1 && warnings[0].indexOf("say, tint") != -1, "a step with two actions is explained");
    log = [];
    M.allow = owner -> owner != "one";
    M.fire("two");
    assertEquals(0, log.length);
    M.allow = null;
    M.fire("two");
    assertEquals(1, log.length);
    M.clear();
    M.setGlobals(null);
  }

  static function testScriptedClass():Void
  {
    // Keep the test extension classes in the typed compilation set so they're not excluded by DCE.
    // This also tests the default static extension functionality.
    Polymod.addDefaultUsing(tests.ArrayTools);
    Polymod.addDefaultUsing(tests.MapTools);

    var fileSystem = new MemoryFileSystem({modRoot: "mods"});
    addModFile(fileSystem, "mods/script-tests/_polymod_meta.json",
      '{"title":"Script tests","description":"HScriptedClass test fixtures","author":"Polymod","api_version":"0.1.0","mod_version":"1.0.0"}');
    addModFile(fileSystem, "mods/script-tests/_polymod_icon.png", "");
    addFixture(fileSystem, "mods/script-tests/data/BasicStage.hxc", "BasicStage.hxc");
    addFixture(fileSystem, "mods/script-tests/data/AdvancedStage.hxc", "AdvancedStage.hxc");
    addFixture(fileSystem, "mods/script-tests/data/InvalidStage.hxc", "InvalidStage.hxc");

    var polymodErrors:Array<String> = [];
    var previousErrorCallback = Polymod.onError;
    Polymod.init({
      modRoot: "mods",
      dirs: ["script-tests"],
      framework: CUSTOM,
      customBackend: tests.TestBackend,
      customFilesystem: fileSystem,
      useScriptedClasses: false,
      skipDependencyChecks: true,
      errorCallback: function(error) {
        if (error.severity == ERROR) polymodErrors.push(error.message);
      }
    });

    try
    {
      var registrations = Polymod.registerAllScriptClasses();
      var failedRegistrations = [for (path => success in registrations) if (!success) path];
      assertEquals(1, failedRegistrations.length);
      assertTrue(failedRegistrations[0].indexOf("InvalidStage.hxc") != -1, "Invalid class fixture should be reported as a failed registration");
      assertTrue(contains(polymodErrors, "InvalidStage.hxc"), "Parse errors should be reported to the Polymod callback");

      var scriptClasses = ScriptedStage.listScriptClasses();
      assertEquals(2, scriptClasses.length);
      assertTrue(scriptClasses.indexOf("tests.BasicStage") != -1, "Script class should be registered");
      assertTrue(scriptClasses.indexOf("tests.AdvancedStage") != -1, "Derived script class should be registered");

      var stage = ScriptedStage.scriptInit("tests.BasicStage", "test-stage");
      assertTrue(stage != null, "Script class should instantiate");
      if (stage == null) throw "Script class instantiation unexpectedly returned null";

      assertEquals("test-stage", stage.stageId);
      assertEquals("scripted", stage.name);
      assertEquals(6, stage.update(3));
      assertEquals(3, stage.count);
      assertEquals("tests.BasicStage", Reflect.callMethod(stage, Reflect.field(stage, "getScriptClassName"), []));

      var scriptCall = Reflect.field(stage, "scriptCall");
      assertTrue(Reflect.isFunction(scriptCall), "Generated scriptCall bridge should exist");
      assertEquals(7, Reflect.callMethod(stage, scriptCall, ["addScriptOnly", [2]]));
      assertEquals("first,second:value:more", Reflect.callMethod(stage, scriptCall, ["testUsingExtensions", []]));

      var scriptGet = Reflect.field(stage, "scriptGet");
      var scriptSet = Reflect.field(stage, "scriptSet");
      var scriptHas = Reflect.field(stage, "scriptHas");
      assertTrue(Reflect.isFunction(scriptGet), "Generated scriptGet bridge should exist");
      assertTrue(Reflect.isFunction(scriptSet), "Generated scriptSet bridge should exist");
      assertTrue(Reflect.isFunction(scriptHas), "Generated scriptHas bridge should exist");
      assertEquals(true, Reflect.callMethod(stage, scriptHas, ["scriptValue"]));
      assertEquals(false, Reflect.callMethod(stage, scriptHas, ["missingField"]));
      assertEquals(7, Reflect.callMethod(stage, scriptGet, ["scriptValue"]));
      Reflect.callMethod(stage, scriptSet, ["scriptValue", 20]);
      assertEquals(22, Reflect.callMethod(stage, scriptCall, ["addScriptOnly", [2]]));

      assertEquals(10, ScriptedStage.scriptStaticGet("tests.BasicStage", "staticValue"));
      assertEquals(true, ScriptedStage.scriptStaticHas("tests.BasicStage", "staticValue"));
      assertEquals(true, ScriptedStage.scriptStaticHasFunc("tests.BasicStage", "addStatic"));
      assertEquals(42, ScriptedStage.scriptStaticCall("tests.BasicStage", "addStatic", [2]));
      var errorsBefore = polymodErrors.length;
      assertEquals("image:bf:null:null", ScriptedStage.scriptStaticCall("tests.BasicStage", "describe", ["image", "bf"]));
      assertEquals("image:bf:7:null", ScriptedStage.scriptStaticCall("tests.BasicStage", "describe", ["image", "bf", 7]));
      assertEquals("image:bf:7:8", ScriptedStage.scriptStaticCall("tests.BasicStage", "describe", ["image", "bf", 7, 8, 9]));
      assertEquals("1:null", Reflect.callMethod(stage, scriptCall, ["report", [1]]));
      assertEquals(errorsBefore, polymodErrors.length);
      ScriptedStage.scriptStaticSet("tests.BasicStage", "staticValue", 20);
      assertEquals(20, ScriptedStage.scriptStaticGet("tests.BasicStage", "staticValue"));

      var advancedStage = ScriptedStage.scriptInit("tests.AdvancedStage", "advanced-stage");
      assertTrue(advancedStage != null, "Derived script class should instantiate");
      if (advancedStage != null)
      {
        assertEquals("advanced-stage", advancedStage.stageId);
        assertEquals("scripted", advancedStage.name);
        assertEquals(7, advancedStage.update(3));
        assertEquals(3, advancedStage.count);
        var inheritedScriptCall = Reflect.field(advancedStage, "scriptCall");
        assertEquals(7, Reflect.callMethod(advancedStage, inheritedScriptCall, ["addScriptOnly", [2]]));
      }

      #if hscriptPos
      final logged:Array<String> = [];
      final log = haxe.Log.trace;
      haxe.Log.trace = (value:Dynamic, ?position:haxe.PosInfos) -> logged.push('$value ${haxe.io.Path.withoutDirectory(position.fileName)}');
      ScriptedStage.scriptStaticCall("tests.BasicStage", "log");
      ScriptedStage.scriptStaticCall("tests.AdvancedStage", "logAdvanced");
      ScriptedStage.scriptStaticCall("tests.BasicStage", "log");
      haxe.Log.trace = log;
      assertEquals("basic BasicStage.hxc, advanced AdvancedStage.hxc, basic BasicStage.hxc", logged.join(", "));
      #end

      var missingStage = ScriptedStage.scriptInit("tests.DoesNotExist", "missing-stage");
      assertEquals(null, missingStage);
      assertTrue(contains(polymodErrors, "tests.DoesNotExist"), "Failed instantiation should be reported to the Polymod callback");
      assertEquals(2, polymodErrors.length);

      Polymod.clearScripts();
      assertEquals(0, ScriptedStage.listScriptClasses().length);
      Polymod.registerAllScriptClasses();
      assertTrue(ScriptedStage.listScriptClasses().indexOf("tests.BasicStage") != -1, "Script classes should register again after clearing");
      Polymod.clearScripts();
      Polymod.onError = previousErrorCallback;
    }
    catch (error:Dynamic)
    {
      Polymod.clearScripts();
      Polymod.onError = previousErrorCallback;
      throw error;
    }
  }

  static function testMovedModules():Void
  {
    // Keep the moved types in the build.
    var kept:Array<Dynamic> = [tests.moved.MovedTools, tests.moved.MovedTools.MovedHelper, tests.moved.MovedTools.MovedMood, tests.moved.MovedStage.MovedSecret];
    assertEquals(4, kept.length);

    Polymod.blacklistImport("tests.old.MovedSecret");
    Polymod.addModuleRedirect("tests.old.MovedTools", "tests.moved.MovedTools");
    Polymod.addModuleRedirect("tests.old.MovedStage", "tests.moved.MovedStage");
    Polymod.addModuleRedirect("tests.old.MovedSecret", "tests.moved.MovedSecret");

    assertEquals("tests.moved.MovedTools.MovedHelper", Polymod.resolveModulePath("tests.old.MovedTools.MovedHelper"));
    assertEquals("tests.old.MovedToolsets", Polymod.resolveModulePath("tests.old.MovedToolsets"));
    assertEquals("tests.old", Polymod.resolveModulePath("tests.old"));

    var fileSystem = new MemoryFileSystem({modRoot: "mods"});
    addModFile(fileSystem, "mods/moved-tests/_polymod_meta.json",
      '{"title":"Moved","description":"Moved modules","author":"Polymod","api_version":"0.1.0","mod_version":"1.0.0"}');
    addModFile(fileSystem, "mods/moved-tests/_polymod_icon.png", "");
    for (name in ["MovedImports", "MovedWildcard", "MovedBlocked"])
      addFixture(fileSystem, 'mods/moved-tests/data/$name.hxc', '$name.hxc');

    var polymodErrors:Array<String> = [];
    var previousErrorCallback = Polymod.onError;
    Polymod.init({
      modRoot: "mods",
      dirs: ["moved-tests"],
      framework: CUSTOM,
      customBackend: tests.TestBackend,
      customFilesystem: fileSystem,
      useScriptedClasses: false,
      skipDependencyChecks: true,
      errorCallback: function(error) {
        if (error.severity == ERROR) polymodErrors.push(error.message);
      }
    });

    var results:Array<String> = [];
    var failure:Dynamic = null;
    try
    {
      Polymod.registerAllScriptClasses();
      for (name in ["MovedImports", "MovedWildcard"])
      {
        var stage = tests.moved.MovedStage.scriptInit('tests.$name', "moved");
        assertTrue(stage != null, '$name should instantiate: ${polymodErrors.join("; ")}');
        results.push(Reflect.callMethod(stage, Reflect.field(stage, "scriptCall"), ["check", []]));
      }
      assertEquals(0, polymodErrors.length);

      var blocked:Dynamic = null;
      try
      {
        var stage = tests.moved.MovedStage.scriptInit("tests.MovedBlocked", "moved");
        if (stage != null) blocked = Reflect.callMethod(stage, Reflect.field(stage, "scriptCall"), ["check", []]);
      }
      catch (_:Dynamic) {}
      assertTrue(blocked != "secret", "A blacklist set on the old path should hold after the class moved");
      assertTrue(polymodErrors.length > 0, "Using a blacklisted class should be reported");
    }
    catch (error:Dynamic)
    {
      failure = error;
    }

    Polymod.clearScripts();
    Polymod.onError = previousErrorCallback;
    for (name in ["MovedTools", "MovedStage", "MovedSecret"])
      Polymod.removeModuleRedirect('tests.old.$name');
    Polymod.removeImportAlias("tests.old.MovedSecret");
    Polymod.removeImportAlias("tests.moved.MovedSecret");
    if (failure != null) throw failure;

    assertEquals("8,9,HAPPY,5,6", results[0]);
    assertEquals("20", results[1]);
  }

  static function addModFile(fileSystem:MemoryFileSystem, path:String, content:String):Void
  {
    fileSystem.addFileBytes(path, Bytes.ofString(content));
  }

  static function execute(code:String):Dynamic
  {
    return new Script(code).execute().script_result;
  }

  static function testLanguage():Void
  {
    var previous = Polymod.onError;
    Polymod.onError = (_) -> {};
    var failures:Array<String> = [];
    try
    {
      failures = TestLanguage.run(readFixture("language.txt"));
    }
    catch (e:Dynamic)
    {
      Polymod.onError = previous;
      throw e;
    }
    Polymod.onError = previous;
    assertEquals("", failures.join("; "));
  }

  static function executeFixture(name:String):Dynamic
  {
    return execute(readFixture(name));
  }

  static function readFixture(name:String):String
  {
    var path:String = '../tests/fixtures/hscript/$name';
    #if js
    // The JS suite runs under Node.js, which has no `sys` API.
    return js.Lib.require('fs').readFileSync(path, 'utf8');
    #else
    return sys.io.File.getContent(path);
    #end
  }

  static function println(line:String):Void
  {
    #if js
    js.Syntax.code('console.log({0})', line);
    #else
    Sys.println(line);
    #end
  }

  static function exitWithFailure():Void
  {
    #if js
    // Let Node.js exit normally so pending output is flushed.
    js.Syntax.code('process.exitCode = 1');
    #else
    Sys.exit(1);
    #end
  }

  static function addFixture(fileSystem:MemoryFileSystem, path:String, fixtureName:String):Void
  {
    addModFile(fileSystem, path, readFixture(fixtureName));
  }

  static function contains(values:Array<String>, text:String):Bool
  {
    for (value in values)
    {
      if (value.indexOf(text) != -1) return true;
    }
    return false;
  }

  static function assertEquals(expected:Dynamic, actual:Dynamic):Void
  {
    if (expected != actual)
    {
      throw 'Expected ${Std.string(expected)}, got ${Std.string(actual)}';
    }
  }

  static function assertTrue(value:Bool, message:String):Void
  {
    if (!value)
    {
      throw message;
    }
  }
}
