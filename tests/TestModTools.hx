import polymod.mods.ModDoctor;
import polymod.mods.ModFingerprint;
import polymod.mods.ModProfiles;
import sys.FileSystem;
import sys.io.File;

class TestModTools
{
  static var checks = 0;
  static var failures = 0;

  static function check(v:Bool, label:String)
  {
    checks++;
    if (!v)
    {
      failures++;
      Sys.println('FAIL ' + label);
    }
  }

  static function write(path:String, content:String)
  {
    final dir = haxe.io.Path.directory(path);
    if (!FileSystem.exists(dir)) FileSystem.createDirectory(dir);
    File.saveContent(path, content);
  }

  static function main()
  {
    final root = '/tmp/pmt/mod';
    if (FileSystem.exists(root)) Sys.command('rm', ['-rf', root]);
    write('$root/images/characters/bf.png', 'PNGDATA');
    write('$root/images/characters/bf.xml', '<?xml version="1.0"?><TextureAtlas imagePath="bf.png"></TextureAtlas>');
    write('$root/images/characters/pico.png', 'PICODATA');
    write('$root/images/ghost.xml', '<TextureAtlas imagePath="ghost.png"/>');
    write('$root/data/a.json', '{"same":true}');
    write('$root/data/copy/a.json', '{"same":true}');
    write('$root/data/empty.txt', '');
    write('$root/Data/A.json', '{"x":1}');
    write('$root/_polymod_textures.json', '{}');
    FileSystem.createDirectory('$root/unused/deeper');

    final shallow = ModFingerprint.of(root);
    final deep = ModFingerprint.of(root, true);
    check(shallow.files == 8 && deep.files == 8, 'fingerprint ignores the texture manifest ${shallow.files}');
    check(shallow.id.length == 16 && shallow.id == ModFingerprint.id(root), 'fingerprint is stable');
    write('$root/data/a.json', '{"same":false}');
    final changed = ModFingerprint.of(root, true);
    check(changed.id != deep.id, 'deep fingerprint sees content changes');
    final difference = ModFingerprint.diff(deep, changed);
    check(!difference.same && difference.changed.join(',') == 'data/a.json', 'diff finds the changed file ${difference.changed}');
    final restored = ModFingerprint.fromJson(ModFingerprint.toJson(changed));
    check(restored != null && ModFingerprint.diff(changed, restored).same, 'fingerprint json round trip');
    write('$root/data/a.json', '{"same":true}');

    final report = ModDoctor.check(root);
    final text = ModDoctor.summary(report);
    check(report.reclaimable == 13, 'duplicates reclaimable ${report.reclaimable}');
    check(text.indexOf('Same file 2 times') >= 0, 'duplicate found');
    check(text.indexOf('Atlas without its image: images/ghost.xml') >= 0, 'atlas missing image');
    check(text.indexOf('Character image without atlas data: images/characters/pico.png') >= 0, 'image missing atlas');
    check(text.indexOf('Empty file: data/empty.txt') >= 0, 'empty file');
    check(text.indexOf('Empty folder: unused') >= 0, 'empty folder');
    check(text.indexOf('only differ in case') >= 0, 'case clash');

    final saved:Array<String> = [];
    ModProfiles.load = () -> saved.length > 0 ? saved[saved.length - 1] : null;
    ModProfiles.save = json -> saved.push(json);
    ModProfiles.reload();
    ModProfiles.store('Weekend', ['psych-mod', 'vs-pico'], 'Friday night');
    ModProfiles.store('Solo', ['vs-pico']);
    ModProfiles.reload();
    check(ModProfiles.list().length == 2 && ModProfiles.list()[0].name == 'Solo', 'profiles saved and sorted');
    final weekend = ModProfiles.get('weekend');
    check(weekend != null && weekend.mods.length == 2 && weekend.description == 'Friday night', 'profile lookup ignores case');
    final status = ModProfiles.check(weekend, ['VS-Pico', 'other']);
    check(status.available.join(',') == 'VS-Pico' && status.missing.join(',') == 'psych-mod', 'profile check');
    final code = ModProfiles.exportCode(weekend);
    check(StringTools.startsWith(code, 'polymod:'), 'export code');
    ModProfiles.remove('weekend');
    check(!ModProfiles.exists('Weekend'), 'remove');
    final imported = ModProfiles.importCode(code);
    check(imported != null && imported.name == 'Weekend' && ModProfiles.exists('weekend'), 'import code');
    check(ModProfiles.rename('Weekend', 'Party') && ModProfiles.exists('party') && !ModProfiles.exists('weekend'), 'rename');
    check(ModProfiles.importCode('polymod:garbage') == null, 'bad code');

    final scopedId = polymod.backends.PolymodAssetLibrary.scoped('assets/images/characters/BOYFRIEND.png', 'kapi');
    check(scopedId == 'assets/images/@@kapi/characters/BOYFRIEND.png', 'scoped id $scopedId');
    final scope = polymod.backends.PolymodAssetLibrary.scopeOf(scopedId);
    check(scope != null && scope.modId == 'kapi' && scope.id == 'assets/images/characters/BOYFRIEND.png', 'scope parsed');
    check(polymod.backends.PolymodAssetLibrary.unscope('images/@@m/x.png') == 'images/x.png', 'unscope');
    check(polymod.backends.PolymodAssetLibrary.scopeOf('assets/images/mail@@x/y.png') == null, 'marker must start a folder');
    check(polymod.backends.PolymodAssetLibrary.scoped(scopedId, 'other') == scopedId, 'no double scope');

    final watchRoot = '/tmp/pmt/watch';
    if (FileSystem.exists(watchRoot)) Sys.command('rm', ['-rf', watchRoot]);
    write('$watchRoot/images/a.png', 'A');
    write('$watchRoot/data/b.json', '{}');
    write('$watchRoot/_polymod_textures.json', '{}');
    final watcher = new polymod.mods.ModWatcher([watchRoot], ['watched']);
    watcher.start(false);
    check(watcher.files == 2, 'watcher ignores polymod files ${watcher.files}');
    check(watcher.scanNow().length == 0, 'no changes at start');
    Sys.sleep(1.1);
    write('$watchRoot/images/a.png', 'AA');
    write('$watchRoot/scripts/c.lua', 'x');
    FileSystem.deleteFile('$watchRoot/data/b.json');
    final found = watcher.scanNow();
    found.sort((a, b) -> Reflect.compare(a.path, b.path));
    check(found.length == 3, 'three changes ${found.length}');
    check(found[0].path == 'data/b.json' && found[0].kind == polymod.mods.ModWatcher.ModChangeKind.REMOVED, 'removed file');
    check(found[1].path == 'images/a.png' && found[1].kind == polymod.mods.ModWatcher.ModChangeKind.CHANGED && found[1].assetId == 'assets/images/a.png', 'changed file');
    check(found[2].kind == polymod.mods.ModWatcher.ModChangeKind.ADDED && found[2].extension == 'lua' && found[2].modId == 'watched', 'added file');
    check(watcher.scanNow().length == 0, 'changes reported once');

    Sys.println('$checks checks, $failures failures');
    if (failures > 0) Sys.exit(1);
  }
}
