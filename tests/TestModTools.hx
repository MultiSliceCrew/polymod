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

    function meta(id:String, ?deps:Array<String>, ?after:Array<String>, ?before:Array<String>, ?incompatible:Array<String>):polymod.Polymod.ModMetadata
    {
      final m = polymod.Polymod.ModMetadata.generate(id);
      if (deps != null) for (dep in deps) m.dependencies.set(dep, '*');
      m.loadAfter = after ?? [];
      m.loadBefore = before ?? [];
      m.incompatible = incompatible ?? [];
      return m;
    }
    final lib = meta('lib');
    final skin = meta('skin', null, ['week']);
    final week = meta('week', ['lib']);
    final early = meta('early', null, null, ['lib']);
    final sorted = polymod.mods.ModLoadOrder.sort([skin, week, lib, early]);
    final names = [for (m in sorted.mods) m.id].join(',');
    check(names == 'early,lib,week,skin', 'load order $names');
    check(sorted.moved && sorted.cycles.length == 0, 'order moved without cycles');
    final stable = polymod.mods.ModLoadOrder.sort([lib, week]);
    check(!stable.moved, 'sorted list stays the same');
    final loopA = meta('a', null, ['b']);
    final loopB = meta('b', null, ['a']);
    check(polymod.mods.ModLoadOrder.sort([loopA, loopB]).cycles.length == 1, 'cycle found');
    final bad = meta('bad', ['lib', 'gone'], null, null, ['week']);
    final report = polymod.mods.ModLoadOrder.analyze([bad, week], [bad, week, lib]);
    check(report.missing.length == 3 && report.toEnable.join(',') == 'lib', 'missing dependencies ${report.missing.length} ${report.toEnable}');
    check(report.incompatible.length == 1 && polymod.mods.ModLoadOrder.hasProblems(report), 'incompatible pair');
    check(polymod.mods.ModLoadOrder.summary(report).indexOf('turned off') >= 0, 'summary mentions disabled dependency');
    check(polymod.mods.ModLoadOrder.sortIds(['skin', 'week', 'unknown'], [skin, week]).join(',') == 'week,skin,unknown', 'sort ids');

    final exported = polymod.mods.ModExporter.exportMod(root, '/tmp/pmt/out', '1.0 beta');
    check(StringTools.endsWith(exported.path, 'mod-1.0_beta.zip') && FileSystem.exists(exported.path), 'export path ${exported.path}');
    final zipped = haxe.zip.Reader.readZip(File.read(exported.path));
    final names = [for (entry in zipped) entry.fileName];
    check(names.indexOf('mod/data/a.json') >= 0 && names.indexOf('mod/_polymod_textures.json') < 0, 'export skips polymod files ${names.length}');
    check(exported.files == names.length && names.length == 8, 'export file count ${exported.files}');
    var roundTrip = '';
    for (entry in zipped)
      if (entry.fileName == 'mod/images/characters/bf.xml') roundTrip = haxe.zip.Reader.unzip(entry).toString();
    check(StringTools.startsWith(roundTrip, '<?xml'), 'export data round trip');

    final psych = polymod.mods.ModSettings.parse('[{"name": "Hard Mode", "save": "hardMode", "type": "bool", "value": true}, {"name": "Volume", "save": "vol", "type": "percent", "value": 0.5}, {"name": "Skin", "save": "skin", "type": "string", "value": "b", "options": ["a", "b"]}, {"name": "Dodge", "save": "dodge", "type": "keybind", "keyboard": "SPACE"}]');
    check(psych.length == 4 && psych[0].id == 'hardMode' && psych[0].label == 'Hard Mode' && psych[0].defaultValue == true, 'psych settings ids');
    check(psych[1].type == NUMBER && psych[1].max == 1 && psych[1].defaultValue == 0.5, 'psych percent');
    check(psych[2].type == CHOICE && psych[2].defaultValue == 'b' && psych[3].type == KEY && psych[3].defaultValue == 'SPACE', 'psych choice and key');

    final shelf = '/tmp/pmt/shelf';
    write('$shelf/one/_polymod_meta.json', '{}');
    write('$shelf/two/_polymod_meta.json', '{}');
    write('$shelf/notes.txt', 'x');
    final state = new polymod.mods.ModFolderState(shelf);
    check(state.changes() == null && !state.changed() && !state.poll(), 'nothing changed in the mods folder');
    write('$shelf/three/data/x.json', '{}');
    write('$shelf/two/_polymod_meta.json', '{"title": "Two"}');
    check(state.poll(), 'a new mod is noticed');
    final difference = state.changes();
    check(difference != null && difference.added.join(',') == 'three' && difference.updated.join(',') == 'two' && difference.removed.length == 0, 'new and replaced mods $difference');
    write('$shelf/one/_polymod_icon.png', 'icon');
    check(state.poll(1) || state.poll(1) || state.poll(1), 'a replaced mod is noticed in a few calls');
    state.capture();
    FileSystem.deleteFile('$shelf/three/data/x.json');
    FileSystem.deleteDirectory('$shelf/three/data');
    FileSystem.deleteDirectory('$shelf/three');
    check(state.changes().removed.join(',') == 'three', 'a removed mod is noticed');

    final owned = (text:String, folder:String) -> polymod.mods.ModIntake.read(text, '_polymod_meta.json', folder);
    final shelfMods = [
      owned('{"title": "Neon Nights", "mod_version": "1.2.0", "contributors": ["Ana"], "keep": ["saves/"]}', 'neon'),
      owned('{"title": "Base Pack", "mod_version": "2.0.0"}', 'base'),
      owned('{"title": "Loud", "mod_version": "1.0.0", "incompatible": ["fresh"]}', 'loud'),
      owned('{"title": "Paged", "mod_version": "1.0.0", "homepage": "https://gamebanana.com/mods/123"}', 'paged')
    ];
    final intake = (text:String, folder:String) -> polymod.mods.ModIntake.check(owned(text, folder), folder, shelfMods);
    var arrival = intake('{"title": "Neon Nights!", "mod_version": "1.10.0", "contributors": ["ana", "Beto"], "keep": ["../x", "settings.json"]}', 'Neon Nights v1.10');
    check(arrival.relation == UPDATE && arrival.folder == 'neon' && arrival.replace, 'an update goes where the mod is ${arrival.relation} ${arrival.folder}');
    check(arrival.keep.join(',') == 'settings.json,saves', 'what stays after an update ${arrival.keep}');
    check(intake('{"title": "Neon Nights", "mod_version": "1.2.0", "contributors": ["Ana"]}', 'x').relation == SAME, 'the same version');
    check(intake('{"title": "Neon Nights", "mod_version": "1.1.9", "contributors": ["Ana"]}', 'x').relation == OLDER, 'an older version');
    check(intake('{"title": "Neon Nights", "mod_version": "3.0.0", "contributors": ["Someone"]}', 'x').relation == NEW, 'the same name from someone else');
    arrival = intake('{"title": "Something", "mod_version": "1.0.0", "contributors": ["Ana"]}', 'neon');
    check(arrival.relation == OTHER && !arrival.replace, 'a folder that another mod uses');
    check(intake('{"title": "Renamed", "mod_version": "1.1.0", "homepage": "http://www.gamebanana.com/mods/123/"}', 'paged').relation == UPDATE, 'the same page and folder');
    arrival = intake('{"title": "Fresh", "mod_version": "1.0.0", "dependencies": {"base": ">=3.0.0", "gone": "*"}}', 'fresh');
    check(arrival.missing.length == 1 && arrival.missing[0].id == 'gone' && arrival.wrongVersion.length == 1 && arrival.incompatible.length == 1, 'what a new mod needs');
    check(polymod.mods.ModIntake.summary(arrival).length == 3, 'summary of a new mod');
    final declared = polymod.mods.ModIntake.read('{"id": "base", "name": "Base", "version": "2.1.0"}', 'mod.json', 'folder');
    check(declared.id == 'base' && polymod.mods.ModIntake.check(declared, 'folder', shelfMods).relation == UPDATE, 'the ID of a mod.json');

    final quickList = new polymod.fs.SysFileSystem({modRoot: shelf});
    final slow = quickList.readDirectoryRecursive(shelf);
    polymod.fs.SysFileSystem.listTree = path -> ['$path-quick'];
    check(slow.length > 0 && quickList.readDirectoryRecursive(shelf)[0] == '$shelf-quick', 'a faster way to list folders');
    polymod.fs.SysFileSystem.listTree = null;

    Sys.println('$checks checks, $failures failures');
    if (failures > 0) Sys.exit(1);
  }
}
