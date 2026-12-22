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
    run("array indexing", testArrayIndexing);
    run("switch patterns", testPatterns);
    run("rest, spread, inline var, quoted keys and null coalescing", testSyntax);
    run("truthiness", testTruthiness);
    run("invalid syntax", testInvalidSyntax);
    run("script asset loading and cache", testScriptAssetLoading);
    run("HScriptedClass integration", testScriptedClass);
    run("moved modules", testMovedModules);
    run("redirects, variants and settings", testRedirectsAndVariants);
    run("mod permissions", testPermissions);
    run("mod conflicts", testConflicts);
    run("script linter", testLinter);
    #if sys
    run("parse cache on disk", testDiskParseCache);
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
    assertEquals(canonical(first), canonical(second));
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
