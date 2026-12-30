import haxe.io.Bytes;
import polymod.Polymod;
import polymod.fs.MemoryFileSystem;
import polymod.hscript.ScriptRunner.Script;
import polymod.hscript._internal.PolymodScriptClass;

using StringTools;

/**
 * Runs the cases of `fixtures/hscript/language.txt`, which cover what scripts can use of Haxe.
 */
class TestLanguage
{
  /**
   * Functions that only the scripts use, so that the compiler keeps them.
   */
  static final used:Array<Dynamic> = [Date.now().getFullYear(), Lambda.count([])];

  /**
   * @return What went wrong, one line for each case that failed.
   */
  public static function run(text:String):Array<String>
  {
    var failures:Array<String> = [];
    var fileSystem = new MemoryFileSystem({modRoot: "mods"});
    fileSystem.addFileBytes("mods/language/_polymod_meta.json", Bytes.ofString(
      '{"title":"Language","description":"Language tests","author":"Polymod","api_version":"0.1.0","mod_version":"1.0.0"}'));
    fileSystem.addFileBytes("mods/language/_polymod_icon.png", Bytes.ofString(""));

    var classes:Array<{name:String, path:String, expected:String}> = [];

    for (part in text.replace("\r\n", "\n").split("\n### ").slice(1))
    {
      var line:Int = part.indexOf("\n");
      var head:Array<String> = part.substr(2, line - 2).split(" => ");
      var body:String = part.substr(line + 1);

      if (part.startsWith("s "))
      {
        check(failures, head[0], head[1], () -> new Script(body, head[0]).execute().script_result);
        continue;
      }

      var id:String = "t" + classes.length;
      var name:String = "T" + classes.length;
      var pieces:Array<String> = body.split("\n---\n");
      var members:String = pieces.pop().replace("CLS", name).replace("'t.", '\'$id.');
      var before:String = pieces.length > 0 ? pieces[0].replace("t.", '$id.') : "";

      fileSystem.addFileBytes('mods/language/data/$name.hxc', Bytes.ofString('package $id;\n$before\nclass $name {\n$members\n}\n'));
      classes.push({name: head[0], path: '$id.$name', expected: head[1]});
    }

    Polymod.init({
      modRoot: "mods",
      dirs: ["language"],
      framework: CUSTOM,
      customBackend: tests.TestBackend,
      customFilesystem: fileSystem,
      useScriptedClasses: false,
      skipDependencyChecks: true
    });
    Polymod.registerAllScriptClasses();

    for (entry in classes)
      check(failures, entry.name, entry.expected, () -> PolymodScriptClass.callScriptClassStaticFunction(entry.path, "test", []));

    return failures;
  }

  static function check(failures:Array<String>, name:String, expected:String, run:Void->Dynamic):Void
  {
    var result:String = try Std.string(run()) catch (e:Dynamic) 'error: $e';
    if (result != expected) failures.push('$name gave "$result" and not "$expected"');
  }
}
