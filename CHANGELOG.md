# Changelog
All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

# [Unreleased] - MultiSliceCrew fork
## Added
- `polymod.mods.ModIntake` compares a mod that is about to be installed with the ones that are there: whether it is new, an update, the same version, an older one, or a different mod that wants the same folder, and where it should go. It also says which dependencies are missing or have the wrong version and what it doesn't work with, and `summary` tells it in words.
- `keep` in `mod.json` and `_polymod_meta.json` lists files and folders that stay like they are when the mod is updated, such as saves.
- `SysFileSystem.listTree` lets a game give a faster way to list a folder with everything inside of it, used to index the files of each mod.
- `ignore` in `mod.json` and `_polymod_meta.json` lists files and folders of a mod that the game doesn't use.
- `trace` tells the file and the line of the script that calls it. Since the default variables were separated, all the scripts wrote the ones of the first script that ran.
- When the game calls a function of a script with fewer values than it asks for, the missing ones are `null` and a warning tells which, instead of the script failing. Calls between scripts are still checked.
- Merged the changes of FunkinCrew/polymod until December 30: `@patch` on several functions at once, better handling of errors in anonymous functions, moved static fields with `using`, and broken ZIP files that no longer make the game read them whole.
- `enum abstract` in script classes: `enum abstract Difficulty(String) { var EASY; var HARD = 'hard'; }`, with values that count up or take their name when they are left out, and static functions.
- `abstract class` and `abstract function`. A function that nobody wrote says which class has to have it.
- Functions and variables outside of a class, which every class of the file can use by their name.
- `@:structInit` classes: `var config:Config = {speed: 2};`.
- A class of a script with `iterator`, `keyValueIterator`, or `hasNext` and `next` works in `for` loops and comprehensions.
- `Reflect` and `Type` know classes, objects, enums and enum values made in scripts. `ScriptReflection.classes` adds the version of them that a game gives to scripts.
- `getName`, `getIndex`, `getParameters` and `equals` on enum values made in scripts.
- `switch` patterns: constants (`case MAX_LIVES:`), `|` inside of brackets (`case [1, 'a' | 'b']:`), names for a whole pattern (`case all = [_, 2]:`), and arrays and objects inside of each other.
- `typedef Short = some.long.Name;` can be used with `new`, with or without the `;` at the end.
- `0b1010`, `'\x41'` and `'\u{1F600}'`, a comma after the last argument of a call, and metadata and `\u` in plain scripts.
- `tests/fixtures/hscript/language.txt` has more than 350 small cases for what scripts can use of Haxe. A new one is two lines.
- A mod can be a project with a `mod.json`: `id`, `name`, `version`, `authors`, `game`, `dependencies`, `permissions`, `settings`, `conditions`, `registries` and `redirects` in one file (`polymod.mods.ModManifest`). It is checked when the mod loads, with messages that name the field and suggest the right word ("did you mean"), and `ModManifest.schema()` writes a JSON schema for code editors. Mods with `_polymod_meta.json` work as before.
- `polymod.mods.ModProject` reads the folders of these mods: `assets/`, `patches/merge|append|replace/`, `addons/<mod>/`, `variants/<name>/` and `icon.png`. The work folders `art/`, `docs/`, `source/` and `tests/` are never read by the game. `pathOf` and `sourceOf` convert between a file of the project and its path in the game.
- `polymod.mods.ModLayer`, `ModLayerSource` and `polymod.fs.LayeredFileSystem` show the files of a mod at other paths without copying them, for games that accept mods made for another engine or an older version. Several layers can be used at once, and the first one that has a path wins.
- `IFileSystem.diskPath(path)` and `PolymodAssetLibrary.diskFile(id)` give the real file behind an asset, or `null` when it is inside an archive.
- `ModProblems` also tells about mistakes in `mod.json` (`MANIFEST`), content that does not work (`CONTENT`) and mods made for another version of the game (`GAME_VERSION`, with `ModProblems.gameVersion`).
- `ModExporter` leaves the work folders out of the file to share.
- Compiled scripts (`.cppia`) can use classes of other compiled scripts, in the same mod or in another one. They are read first and loaded in the order they need each other, whatever their names are, and a script whose classes are missing is skipped with a message that says which ones and which mod or library could have them.
- `PolymodCppiaClassReference.listModules()` lists every compiled script that is loaded with its classes, size, load time and what it needs, `listCppiaClassesImplementing(name)` finds the classes that implement an interface, and a compiled class can have the static functions `onScriptLoad` and `onScriptUnload`, which run when it is loaded and before it is unloaded or replaced.
- `polymod.fs.ModFileIndex` lists the files of each mod once when it loads, so asking whether a file exists no longer reaches the disk. Loading mods in a game with thousands of files is many times faster. It has `exists`, `resolve` (the real name when only the letter case is different), `isFolder`, `list(folder, extension)` and `update`, can be read from any thread, and `PolymodAssetLibrary.indexOf(modDir)` returns the one of a loaded mod. `PolymodConfig.fileIndex` turns it off.
- `polymod.mods.ModProblems` remembers what is wrong with each mod (metadata, icon, dependencies, mods that need each other, incompatible mods, API version, repeated IDs), with messages ready to show to the player. `onProblem` is called once for each new problem, a problem goes away when the mod is fixed, and `check(enabled, installed)` looks for problems between mods.
- `polymod.util.ImageInfo` reads the format and size of a picture (PNG, JPG, GIF, BMP, QOI, DDS and more) without decoding it, and says what is wrong with a broken one.
- `polymod.mods.ModFolderState` tells which mods were added, removed or replaced since the last time, cheap enough to use while a mod menu is open.
- `ModDependencyGraph.cycles(mods)` lists every group of mods that need each other.
- `JsonTolerant.problem(text)` says in which line and column a JSON file is wrong.
- The mod metadata accepts `contributors` as a list of names or one text (`"Ana, Beto"`), `dependencies` as a list of IDs, `loadAfter`, `loadBefore`, `incompatible` and `permissions` as one text, and numbers or lists where a text is expected.
- `polymod.mods.ModRules` runs mods made without code. A rule is JSON that says when something happens and what to do (`{"on": "beat", "every": 4, "do": "shake 0.01"}`), with `at`, `from`, `to`, `if` (a script expression), `where`, `needs`, `once`, `limit` and `chance`. The game adds the actions with `action(name, run)`, gives values with `setGlobals` and calls `fire(event, value, values)`. `set`, `add`, `toggle`, `wait`, `emit`, `pick` and `stop` are built in, text can hold `{expressions}`, and a value that starts with `=` is calculated. A rule that fails is turned off with one warning, and an action with a typo gets a "did you mean".
- `polymod.mods.ModRegistry` lets mods define their own kinds of data and extend the ones of other mods. `define(name, {folder, schema, defaults})` or a `_polymod_registries.json` in the mod says where the files are and what each field has to be, entries can start from another with `"extends"`, and `get`, `all`, `find`, `ids`, `ownerOf` and `onReload` read them. Wrong fields are reported with the file and what was expected.
- `polymod.mods.ModConditions` checks conditions such as `mod:other >= 1.2`, `!mod:x`, `setting:hard`, `platform:mobile`, joined with `&`, `|` and parentheses, or as `{"all": [], "any": [], "not": ""}`. Games add their own kinds with `register`.
- Folders that are only used when a condition is true: `_compat/<modId>/` is on while that mod is loaded, and `_polymod_conditions.json` sets the condition of any other folder. `_merge` and `_append` work inside them. `Polymod.refreshConditions()` checks them again, for example after a setting changed.
- Files in `_replace/` replace the game file with the same name, so an image can be changed without knowing its folder. When the name exists more than once, part of the path in `_replace/` picks one, and a warning lists the options.
- `"$extends": "path"` (or a list) in any JSON of the game or a mod starts from other files and only changes what is different. Set `PolymodConfig.jsonExtends` to `false` to turn it off.
- Merged the latest FunkinCrew/polymod changes and its better error reporting: script errors tell the file, the class and what to do about them, and mods made for an incompatible API version are refused.
- `Polymod.addModuleRedirect(oldPath, newPath)` keeps scripts working after a source file moved to another package. It covers everything in the file (classes, abstracts, enums, typedefs and secondary types), static field imports, `import package.*`, `using`, superclasses, full paths written in code, patches and the import checker, and aliases and blacklists set on either path hold for both. `resolveModulePath` returns where a path points to now.
- `polymod.hscript.ScriptLinter` checks scripts without running them. `lintModule` (scripted class files) and `lintScript` (plain scripts) report names that do not exist with a "did you mean" hint, unused local variables and imports, code after `return`, `break` and `continue` outside loops, writes to `final` locals, `=` used as a condition, `x = x`, comparisons of a value with itself, repeated object keys, repeated parameters, repeated class fields, `new` of a class that is not imported, and syntax errors. Names inherited from a class the linter can find are known; inside a class that extends one it cannot find, unknown names are not reported. Add names the game gives scripts with `known` or `ScriptLinter.globalNames`.
- Parsed scripts can be kept on disk between runs (`PolymodConfig.scriptCacheFolder`), so the next start skips parsing scripts that did not change. Files are named by a hash of the script and its path, written atomically, and can be cleaned with `ModuleParseCache.pruneDisk` and `clearDisk`. `ModuleParseCache.stats()` also counts disk hits and writes.
- `polymod.hscript.ScriptErrorHints` adds advice to script errors: "did you mean" for unknown variables and classes (from the default imports, import aliases and `extraNames`), what to do with null references, missing fields, blocked classes, syntax errors, final fields and bad loops. Every `ScriptErrors` entry has a `hint`, runtime errors print it, and parse errors also show the lines around the error with `codeFrame`.
- Script classes are parsed on several threads before they are registered (`PolymodConfig.scriptParseThreads`, `0` for one per core), so mods with many scripts load faster. `Polymod.lastPreparseMs` tells how long it took.
- `polymod.mods.ModLiveSwitch` tells whether a mod change can be applied while the game runs or needs a restart (compiled scripts, native files, `startupFolders` or `"restartRequired": "true"` in the metadata), explains why, and applies it with the game's reload.
- Generic type parameters in script functions and classes (`function f<T>(x:T):T`, `class Box<T>`) are accepted and ignored, as in other dynamic targets.
- `new Map<K, V>()` and `new Map()` in scripts make a real map of the right key type.
- `for (i in a...b)` loops run without making an iterator object, which is faster and also works on targets where `IntIterator` methods are inlined away.
- Mod permissions are now enforced in scripts when `ModPermissions.enforce` is on. Guarded classes and fields (files, process, network and clipboard by default, change them with `guard` and `unguard`) need the matching permission from the mod that owns the script, and a blocked use is reported with the mod, the permission and the target, and sent to `ModPermissions.onBlocked`. `permissionFor` tells which permission a class or field needs.
- Mod packages (format 2) store a SHA-256 hash for every file and a digest of the whole package. `ModPack.verify` checks a package, and `install` rejects a mod with missing, changed or extra files when `verifyOnInstall` is on.
- `ModConflicts` marks file conflicts with identical content (`checkContent`), lists only the real ones with `realConflicts`, and reports scripted classes defined by more than one script with `scriptClasses()`, also in `summary`.
- Spread in calls and array literals (`f(...args)`, `[...a, ...b]`) and rest arguments in local functions.
- `inline var` and `inline final` in scripts, and quoted keys in object literals (`{"my-key": 1}`).
- Enum constructor patterns in `switch` for native and scripted enums (`case Some(v)`, `case None`), extractors (`case f(_) => value`), and `getIndex`, `getName`, `getParameters` and `equals` on enum values.
- `polymod.mods.ModApi` lets mods use each other: `expose` a function, `call` it from another mod with a fallback, `callAll` for every mod that offers it, and `available(modId, ">=1.2.0")` to check a mod and its version. `unload` and `prune` remove what a disabled or reloaded mod exposed, along with its `ScriptEvents` listeners, and errors in one mod are reported without stopping the others.
- `polymod.mods.ModMigrations` updates a mod's saved data when a newer version is installed: `add(modId, version, step)` for each version that changed the data, then `run`, `runById` or `runAll` apply the steps between the saved and the loaded version, oldest first, each one once. A step that fails stops there and is tried again next time.
- `polymod.mods.ModResolver` plans mod changes with dependencies: `enable` turns on the installed dependencies (checking their versions) and turns off mods that can't work with it, `disable` also turns off the mods that need it, `repair` fixes a whole list, and `requiredFor` and `describe` explain the plan. Every plan comes back in load order.
- `polymod.mods.ModHotReload` reloads mods while the game runs: it watches the loaded mod folders, waits until the files settle, clears the asset cache, parses and registers the scripts again when they changed, and tells the game what changed (scripts, data, images, audio, added and removed files) with `onBeforeReload` and `onReload`. Call `update()` every frame, or `reloadAll()` to reload everything.
- Regular expression literals in scripts: `~/pattern/flags` (flags `i`, `g`, `m`, `s` and `u`), the same as Haxe source.
- `untyped expr` is accepted in scripts and evaluates `expr`.
- `Interp.onError` lets each interpreter handle its own script errors (for example to show them in game) instead of the global error popup, for top level code, functions and callbacks.
- `Interp.maxLoopIterations` (and `Interp.defaultMaxLoopIterations`) stops `while`, `do while` and `for` loops that run more times than allowed, so a broken script cannot freeze the game.
- `ModMetadata.isGlobal`, read from `isGlobal` in the mod metadata and written back by `toJsonStr()`.
- `Polymod.getLoadedMods()`, `getModMetadata(modId)`, `isModLoaded(modId)`, `isModGlobal(modId)`, `getModIdOf(assetId)` and `listFilesOfMod(modId, type)`.
- Script errors now include the script call stack (`Class.function` for every scripted function being run). `Interp.getScriptStack()` and `Interp.formatScriptStack()` read it at any time.
- A script profiler: set `Interp.profiling = true`, then read `Interp.getProfile()` or `Interp.formatProfile()` for the call count, total time and slowest call of every scripted function. `Interp.resetProfile()` clears it.
- `Interp.maxCallDepth` stops runaway recursion in scripted functions with a clear error.
- `Interp.maxLoopSeconds` (and `Interp.defaultMaxLoopSeconds`) stops loops that run for longer than the given time.
- `polymod.hscript.ScriptEvents`, an event bus shared by every script and the game: `on`, `once`, `off`, `offOwner`, `emit` (returns `false` when a listener returned `false`), `collect`, `has`, `count`, `list` and `clear`. Listeners run by priority, and errors in one listener do not stop the others. The bus is cleared with `Polymod.clearScripts()`.
- `polymod.mods.ModChangelog` reads a mod's `CHANGELOG.md` (versions, dates, sections and items), compares versions, and with `markSeen` and `unseen` shows only what changed since the version the player last saw.
- `polymod.mods.ModStrings` loads mod translations from `_locale`, `locale` or `languages` folders (`.json`, nested keys allowed, or `key = value` text), merged in load order with a language fallback chain (`pt-BR` to `pt` to `en`), `{name}` placeholders, `missing`, `languages` and `ownerOf`.
- `polymod.mods.ModBackup` backs up a mod folder to a zip in `mods/_backups`, keeps the newest `keep` copies, and restores safely through a temporary folder, skipping unsafe paths.
## Fixed
- An error inside of a function was reported where it happened and the function was turned off, even when the script that called it had a `try`. It arrives at the `catch` now, and the function can be called again.
- A variable that holds a function can be called on another object (`button.onPress()`) and on a class (`Events.onStart()`). It said that the function doesn't exist.
- The value of a static variable was read with the names of the class that asked for it first, so `static var ALL = [EASY, HARD]` failed from another class.
- Reading a static variable without a value is `null` instead of an error.
- A syntax error in the middle of a `case` made the next scripts be read wrong.
- A script could not leave out optional arguments when it called a function that a script class replaces, such as `song.listDifficulties('default')`: "Function got too few arguments".
- `catch (e:MyException)` with a class of the script that extends `haxe.Exception`.
- `Std.string` of an enum value made in a script gives `B(4)` instead of `PolymodEnumValue(Kind.B(4))`, like in Haxe.
- The check of scripts before they run (`scriptsPreheat`) reported the names of `switch` patterns as errors.
- On JavaScript, every mod without a file in `_merge` or `_append` gave a warning.
- `ScriptLinter` stopped at scripts with `@:privateAccess` or another metadata without values.
- From FunkinCrew/polymod: script classes and interfaces that extend each other in a circle are reported and left out instead of hanging the game, a file that can not be merged or appended is skipped with a message, an error in one script no longer leaves the loading of the others waiting, static variables that were never read are not started by a reload, and `init` and `scriptInit` of classes that never were scripted call the function of the class.
- Scripts that were read from the disk cache ran about 9% slower than the same scripts just parsed, because their objects were made one field at a time. They are now made like the ones of the parser.
- `ModExporter` lost `_polymod_conditions.json` and `_polymod_registries.json`, so a shared mod worked differently from the original.
- The line and column of a mistake in a JSON file with comments pointed to the wrong place.
- `ignoredFiles` uses the default list when it is not set, as its documentation says.
- `Tools.map` lost the `static` of local variables and the default values of function arguments.
- A mod icon that is empty, damaged or not a picture is left out with a warning (`MOD_INVALID_ICON`), instead of crashing games that draw it. `PolymodConfig.checkIcons` and `maxIconSize` control it.
- Reading `ModMetadata.author` crashed when the metadata had no `contributors`.
- Metadata that is a list, a number or a text is reported as wrong instead of loading a mod without any data.
- When a mod was skipped for a missing dependency, the mods that needed it were reported as a circular dependency and every mod after them was skipped too.
- With `skipDependencyErrors`, mods that need each other are loaded in the order of the list instead of being left out, and optional dependencies in both directions no longer count as circular.
- Listing the assets compared each one with all the others, which took seconds with thousands of files.
- `CachedFileSystem` can be used by several threads.
- An invalid script class is removed by itself, instead of taking its parent class away from the other scripts.
- An arrow function with a block body that used `return` (`(x) -> { return x * 2; }`) returned `null`.
- On C++, a script error thrown inside a function, loop or `try` was caught as a `return`, `break` or `continue` and could be lost.
- `??` no longer swallows the character after it.
- `IntIterator` is always kept, so `for (i in 0...n)` works in projects built with dead code elimination.
- `throw` keeps the thrown value instead of turning it into a string.
- Typed catches only catch values of their type, and are tried in order like in Haxe. An error inside a catch block is no longer caught by the next catch. `catch (e)` without a type is supported.
- Safe navigation now skips the whole chain like Haxe: `a?.b.c`, `a?.b().c` and `a?.b[0]` return `null` when `a` is `null` instead of failing on the next field. The left side is only evaluated once when assigning with `a?.b = value`.
## Changed
- Scripts run much faster: `return` no longer throws an exception, static functions and allowed fields are cached (cleared when the blacklist or overrides change), and locals use a class instead of an anonymous structure. Calls take about a third of the time on C++.
- Merged the latest FunkinCrew/polymod changes.
- Reading an array with a non numeric index (`array["name"]`) returns `null` instead of the first element on C++ targets; float indexes are truncated.

# [2.0.0] - 2026-06-25
This update to Polymod is the culmination of many breaking changes and feature additions made to improve the scripted class system, and make it more closely resemble Haxe source.

Polymod has switched to using its own built-in fork of HScript, with greatly modified capabilities and improved error reporting. Scripted classes can be imported by and instantiated from other scripts, and they can have static variables and methods you can call. `abstract`s, `enum abstract`s, and `typedef`s can be more reliably interacted with from scripts. Script functions can have any number of arguments now (there was previously a limit of 8). Scripted classes can use properties, enums, final variables, static extensions, and string interpolation, and you don't have to extend a base class if you plan to use it from another script. These improvements combine to make scripted classes extremely similar to source code, greatly reducing hassle and debugging caused by incompatibilities.

The update also comes with improved sandboxing, with the ability to blacklist specific fields of any class, as well as case insensitive file access (togglable in PolymodConfig), a refactor of the existing error messages,
## Added
- You can now declare and access static variables and functions of scripted classes, even from other scripts.
- You can directly instantiate a scripted class by name from another script (`new TestClass()` instead of `ScriptedBar.init('TestClass', [])`).
- Scripted classes can now extend an aliased class.
  - For example, if you `import foo.Bar as Baz;`, you can do `class TestClass extends Baz`.
- You can now use the `package` keyword in a scripted class to specify a package name for a scripted class, preventing the `SCRIPTED_CLASS_ALREADY_REGISTERED` warning.
- Added the new function `Polymod.clearAllScriptClasses()` to clear all registered scripted class descriptors.
- Added new generated function to classes implementing `HScriptedClass`:
  - `scriptStaticCall` to invoke a static function on a scripted class.
  - `scriptStaticGet` to retrieve a static variable on a scripted class.
  - `scriptStaticSet` to assign a static variable on a scripted class.
- Added the ability to import and access static fields and methods of `abstract`s.
- Added the ability to import and access values of `enum abstract`s.
- Added the ability to import and access `typedef`s (they will be aliased to the appropriate type).
- Added the new `scriptHas` function to scripted class implementations to check for field existance.
- Added checks to prevent scripts from modifying `final` variables defined outside of scripts.
- Added support for import renaming using the `as` keyword. ([0374891](https://github.com/FunkinCrew/polymod/commit/0374891f363c540235d31546d99b8c30e0301bbd)) - by @KoloInDaCrib in [#190](https://github.com/FunkinCrew/polymod/pull/190)
- Added support for properties, with getters and setters. ([7b5ec58](https://github.com/FunkinCrew/polymod/commit/7b5ec5868064d127b083a13d7d9317bf99407d23)) - by @KoloInDaCrib in [#191](https://github.com/FunkinCrew/polymod/pull/191)
  - When using `var myValue(get, set):Int;`, accessing and assigning `myValue` will instead call `get_myValue` and `set_myValue` respectively.
- Added support for scripted `enum` values, accessible from other scripts. ([6b656e1](https://github.com/FunkinCrew/polymod/commit/6b656e19473e3121ba4d3ec41b7c77f769f9abb4)) - by @lemz1 in [#192](https://github.com/FunkinCrew/polymod/pull/192)
- Added support for the `final` keyword in scripts, preventing reassignment from other classes. ([afb1642](https://github.com/FunkinCrew/polymod/commit/afb16421c19307c99f2bf79624f2b8377e479357)) - by @KoloInDaCrib in [#193](https://github.com/FunkinCrew/polymod/pull/193)
- Added support for scripted classes to import other scripted classes that are in a different package. Scripted classes with the same package will be automatically imported. ([cef484b](https://github.com/FunkinCrew/polymod/commit/cef484b673203b38d1eb00c9d4a98ff46cb3230e)) - by @lemz1 in [#194](https://github.com/FunkinCrew/polymod/pull/194)
- Added the ability to blacklist static or instance fields or methods. ([100508c](https://github.com/FunkinCrew/polymod/commit/100508cc58130c9ad85b509e1fdaa2680990c720)) - by @KoloInDaCrib in [#216](https://github.com/FunkinCrew/polymod/pull/216)
  - Use `Polymod.blacklistStaticFields(Class, Array<String>)` to blacklist static variables or functions from being accessed by scripts.
  - Use `Polymod.blacklistInstanceFields(Class, Array<String>)` to blacklist instance variables or functions from being accessed by scripts.
  - When using `final myValue = 12;`, attempting to reassign the value throws an error.
- Added support for static extensions via the `using` keyword. ([a38e47b](https://github.com/FunkinCrew/polymod/commit/a38e47bd5ffa7eb99ae3f0776afa18532cab10b2)) - by @KoloInDaCrib in [#218](https://github.com/FunkinCrew/polymod/pull/218)
- Added support for scripted classes to extend other scripted classes. ([43a46a2](https://github.com/FunkinCrew/polymod/commit/43a46a298069d7420acffb47ab966b5e436ea45b)) - by @KoloInDaCrib in [#285](https://github.com/FunkinCrew/polymod/pull/285)
- Added support for typedef extensions, and optional fields in typedefs. ([8e3ae45](https://github.com/FunkinCrew/polymod/commit/8e3ae4567eb7457e6bc0b22deb0dd16f4bb15fb3)) - by @Starexify in [#290](https://github.com/FunkinCrew/polymod/pull/290)
- Added support for string interpolation (i.e. you can now use `'${value}'` instead of string concatenation). ([c7922d6](https://github.com/FunkinCrew/polymod/commit/c7922d6c4df26019f62aa10defaea2591257ec71)) - by @NotHyper-474 in [#292](https://github.com/FunkinCrew/polymod/pull/292)
## Changed
- Polymod's scripting systems now utilize an internal, built-in fork of HScript, rather than a separate repository. This allows for new features and support to be added (such as new keywords and syntax) without having to require a specific non-standard version of the Haxelib.
  - Refactored the internal fork of HScript to fold in the extending classes, greatly simplifying the codebase for the HScript implementation.
  - Combined `PolymodExprEx` with `Expr`, unifying the `Error` and `ErrorEx` classes and simplifying the codebase. ([96a9125](https://github.com/FunkinCrew/polymod/commit/96a91252eebe4e49b5dcaecdcc1790c06e52a003)) - by @NotHyper-474 in [#344](https://github.com/FunkinCrew/polymod/pull/344)
- Added improved error messages for the following cases:
  - Attempting to access `this` from a scripted static function.
  - Attempting to access a blacklisted static or instance field.
  - Attempting to declare a field with a duplicate name (previously, this silently replaced the field, leading to weird bugs!). ([93978f4](https://github.com/FunkinCrew/polymod/commit/93978f4103d6c6d6c7cded39bb0f330e975321d8)) - by @KoloInDaCrib in [#261](https://github.com/FunkinCrew/polymod/pull/261)
- Cleaned up a lot of existing error messages to be more clear what they're doing.
- Added a new CheckStyle config, and performed a lot of code cleanup across the project to standardize code style.
- If a mod is skipped because its API version is invalid, it will now output a `MOD_API_VERSION_MISMATCH` warning.
- File accesses are now case insensitive by default, to create similar behavior between Linux and Windows. ([9a66616](https://github.com/FunkinCrew/polymod/commit/9a6661642fbcc05485577064e7ff6d2db148623a)) - by @mikolka9144 in [#212](https://github.com/FunkinCrew/polymod/pull/212)
  - Functionality also implemented for the ZIPFileSystem. Use `PolymodConfig.caseInsensitiveZipLoading` to configure. ([2a7b6f9](https://github.com/FunkinCrew/polymod/commit/2a7b6f9cbf3fceac64815d45f89bbda920de078a)) - by @NotHyper-474 in [#204](https://github.com/FunkinCrew/polymod/pull/204)
- Polymod will automatically clear any cached scripts before loading them again. ([8e8e6e4](https://github.com/FunkinCrew/polymod/commit/8e8e6e467cdc4c97728f004210c2f0adca162289)) - by @KoloInDaCrib in [#247](https://github.com/FunkinCrew/polymod/pull/247)
- Function calls now support an arbitrary number of arguments, up from eight. ([1f407f6](https://github.com/FunkinCrew/polymod/commit/1f407f643503013fa76e36a432395b27e586d962)) - by @NotHyper-474 in [#278](https://github.com/FunkinCrew/polymod/pull/278)
- Scripted classes no longer have to extend anything (a scripted class that has no superclass can only be instantiated from other scripts). ([471ff8b](https://github.com/FunkinCrew/polymod/commit/471ff8b112c50b770701c573ef87d2366d1bb23b)) - by @NotHyper-474 in [#280](https://github.com/FunkinCrew/polymod/pull/280)
- `interface`s and uses of `implements` now get properly parsed instead of throwing an error (they aren't enforced right now, though) ([41087ca](https://github.com/FunkinCrew/polymod/commit/41087ca5498df25e819e2b8144afbac2326947a8)) - by @Starexify in [#284](https://github.com/FunkinCrew/polymod/pull/284)
- The `init` function of scripted class implementations has been renamed to `scriptInit`; this is a breaking change but should be an easy rename. ([1ce3b95](https://github.com/FunkinCrew/polymod/commit/1ce3b95c6d8b13be5bee98a5f6213b6d91485908)) - by @NotHyper-474 in [#286](https://github.com/FunkinCrew/polymod/pull/286)
  - This PR also fixes an issue where constructor arguments wouldn't be parsed correctly.
## Fixed
- Fixed a Null Object Reference error that could occur if a scripted class attempts to extend a superclass which hasn't been imported.
- Optimized the `HScriptedClass` macro to no longer require reflection when the script does not override the function being called.
- When instantiating a `Map` or `Array`, the type of the variable will sometimes be parsed to ensure the correct underlying type is created.
  - For example, `var myValue:Map<String, Dynamic> = [];` used to sometimes instantiate an Array value, causing errors.
- Refactored and cleaned up asset exclusion.
- Fixed issues with asset retrieval through Lime on HTML5.
- Fixed the `list()` function implementation to make it more consistent with Lime's behavior.
- Fixed an issue where attempting to list assets from a specific library would display all assets from all libraries instead.
- Resolve a build error `Type not found: T` caused by not properly deparameterizing scripted class types. ([a9cd7dd](https://github.com/FunkinCrew/polymod/commit/a9cd7dd639a955d0e3d9395e0b58c268d5c863de)) - by @Geokureli in [#178](https://github.com/FunkinCrew/polymod/pull/178)
- Fixed an issue where try/catch blocks would prevent the rest of the function from being called properly. ([3b0f3b5](https://github.com/FunkinCrew/polymod/commit/3b0f3b50e52245312655d9d8e9b5579a4de107a1)) - by @NotHyper-474 in [#199](https://github.com/FunkinCrew/polymod/pull/199)
- `PolymodScriptClass.className` now returns a properly formatted value. ([68bf297](https://github.com/FunkinCrew/polymod/commit/68bf297e7c0e8def140ba84aa27c5b75d61b1a78)) - by @cyn0x8 in [#202](https://github.com/FunkinCrew/polymod/pull/202)
- Fix an issue where `DefineUtil.getDefineBool` would always return false, even if a different default value was provided. ([6fa3e0c](https://github.com/FunkinCrew/polymod/commit/6fa3e0c3de100e9efff016d0a6ad3f9aee57e5c1)) - by @NotHyper-474 in [#208](https://github.com/FunkinCrew/polymod/pull/208)
- Fixed an issue where some expressions would be evaluated twice, causing a deranged context loss error. ([0a0eb88](https://github.com/FunkinCrew/polymod/commit/0a0eb88650faebc9e3304d3db852a1300ad502f1)) - by @NotHyper-474 in [#234](https://github.com/FunkinCrew/polymod/pull/234)
- Fixed an issue where static variables with no expression would throw a Null Object Reference. ([9fcbd40](https://github.com/FunkinCrew/polymod/commit/9fcbd40d365c611b742d12ea49d9e6625a0e61d5)) - by @NotHyper-474 in [#239](https://github.com/FunkinCrew/polymod/pull/239)
- Fixed an issue where `Array.remove()` could not be called on HTML5. ([fe75e70](https://github.com/FunkinCrew/polymod/commit/fe75e70ceed0063baedd1733218687454442a980)) - by @KoloInDaCrib in [#251](https://github.com/FunkinCrew/polymod/pull/251)
- Fixed an issue where local variables would still be in scope in static functions. ([cdf2625](https://github.com/FunkinCrew/polymod/commit/cdf2625329a599c7bfa08cb4d09cf79bdf32720a)) - by @NotHyper-474 in [#281](https://github.com/FunkinCrew/polymod/pull/281)
- Fixed an issue where static extensions couldn't be used in static functions. ([296d895](https://github.com/FunkinCrew/polymod/commit/296d895bb7b8f4b28618ecd463ddfa4fe5bdd205)) - by @NotHyper-474 in [#282](https://github.com/FunkinCrew/polymod/pull/282)
- Fixed an issue where the `is` keyword had the wrong operator priority. ([8e3ae45](https://github.com/FunkinCrew/polymod/commit/8e3ae4567eb7457e6bc0b22deb0dd16f4bb15fb3)) - by @Starexify in [#290](https://github.com/FunkinCrew/polymod/pull/290)
- Fixed an issue where enum constructors couldn't be called with multiple arguments. ([2d260aa](https://github.com/FunkinCrew/polymod/commit/2d260aa6dc7bef31596179c2977bc06b7c6b0959)) - by @Starexify in [#296](https://github.com/FunkinCrew/polymod/pull/296)
- Fixed an issue causing variables to be lost when local functions were called. ([d07f262](https://github.com/FunkinCrew/polymod/commit/d07f262b5ef2105d3a2d140229670536ba42817c)) - by @NotHyper-474 in [#311](https://github.com/FunkinCrew/polymod/pull/311)
- Fixed an issue where the game would crash when attempting to process minimum argument counts for getters and setters. ([00d0909](https://github.com/FunkinCrew/polymod/commit/00d0909cafe611c1cf2064e933a8403ed11e22ab)) - by @Starexify in [#312](https://github.com/FunkinCrew/polymod/pull/312)
- Fixed an issue causing projects to be unable to compile when `hscriptPos` was disabled. ([d3923c0](https://github.com/FunkinCrew/polymod/commit/d3923c049cba1c9b6385d38dcc0897c6072d4a4b)) - by @lemz1 in [#314](https://github.com/FunkinCrew/polymod/pull/314)

# [1.8.0] - 2024-07-26
The version is the result of resolving practical needs that arose from using Polymod with [Friday Night Funkin'](https://github.com/FunkinCrew/Funkin) over the past year and a half!
## Added
- Added the config option `frameworkParams.coreAssetRedirect` which lets you use another directory as your primary `assets/` folder.
  - This is useful if you are hot reloading scripts or other data files!
- Added the `loadScriptsAsync` parameter to `Polymod.init()` to load scripted classes asynchronously.
- Reworked `_append` and `_merge` functionality for JSON.
  - `_append` now adds the keys of the provided JSON to the target JSON.
  - `_merge` now utilizes a [JSONPatch](https://jsonpatch.com/) file to modify the target JSON with operations.
    - This implementation of JSONPatch has been modified to allow for [JSONPath](https://goessner.net/articles/JsonPath/) strings in the `path` argument.
## Changed
- Replaced several instances of the deprecated `@:enum` syntax (via @MAJigsaw77)
- Improved image caching on HTML5 builds.
- Reimplement the `loadBytes` function so that it properly loads the files's contents asynchronously.
  - Also reimplemented `loadImage` and `loadText` to be properly asynchronous.
- Made improvements to error handling for script parsing.
- Greatly improved the speed of Lime's `Assets.list()` function.
- Added proper handling for calls to `throw` in scripts.
- Fixed an issue when using HScript 2.5.0.
- Improve parsing of scripted superclass types.
- Improve error handling when a function called by a script throws an uncaught exception.
## Fixed
- Fix an issue where variables may not resolve properly when assigned to `null`.
- Fixed an issue where scripts could not access or import enums.
- Fixed a build issue with the HashLink library.
- Fixed an issue where Polymod's Lime backend would destroy the underlying library's cached assets.
- Fixed an issue where invalid `coreAssetRedirect` paths would crash the game.
- Fixed an issue where `coreAssetRedirect` wouldn't allow accessing files from the default library.
- Fixed an issue where Polymod would fail to build if HScript wasn't installed (via @MAJigsaw77)
- Fixed an issue with a null object reference in the script parser (via @AltronMaxX)
- Fixed an issue with loading custom fonts (via @gamerbross)

## [1.7.0] - 2023-01-16
This version has been postponed for a while, but adds several powerful features. A dependency system, support for zipped mods (on both desktop and HTML5!), reworks to versioning functions, and more.
## Added
- Added the `dependencies` key to the ModMetadata format.
  - Example: `{"modA": "1.0.0", "modB": "3.*", "modC": "1.9.0 - 2.3.0"}`
    - Add an object of key/value pairs to your `_polymod_meta.json` file, where the key is the mod ID and the value is the version rule.
    - Version rules can match any of those seen in [node-semver](https://github.com/npm/node-semver).
  - Mods provided in the dependency list must be loaded in order for this mod to be loaded.
    - The provided mod list will be reordered to account for dependencies, as needed, and maintaining order otherwise.
    - Missing dependencies, mismatched dependency versions, or cyclical dependencies will result in an error. See `skipDependencyErrors` for more info.
- Added the `optionalDependencies` key to the ModMetadata format.
  - Mods provided in the optional dependencies list will reorder the dependency list, but will not cause dependency errors if absent.
- Added the `skipDependencyChecks` parameter to `Polymod.init()`.
  - Defaults to `false`.
  - Setting this option to `true` will skip checks for the presence of mandatory dependencies, and prevent reordering the mod load list.
  - Enabling this option is NOT recommended, since it may break mods which rely on their dependencies.
- Added the new `ZipFileSystem`.
  - Enable it with `Polymod.init({customFilesystem: polymod.fs.ZipFileSystem})`.
  - On desktop platforms, ZipFileSystem automatically behaves like SysFileSystem with the additional capability of loading mods from ZIP files (compressed or uncompressed) as though they were folders instead.
  - On HTML5 builds, ZipFileSystem will instead act like a MemoryFileSystem which can load a mod when provided the byte data of a ZIP file.
    - After loading mods, you may need to wait a short time before reloading any images. This is because the browser must asynchronously preload the image data before it can be provided to Haxe.
- Added a convenience functions to handle loading and unloading of mods at runtime.
  - `loadOnlyMods()` loads a given set of mods, by re-initializing the framework with the appropriate mods enabled.
    - This is as opposed to `loadMods()`, which appends to the mod list rather than setting it.
  - Note you may need to call `clearCache()` depending on your framework and your app's current state.
- Added import aliasing and blacklist system for scripted classes.
  - Call `Polymod.addImportAlias('full.class.Path', TargetClass)` to replace any instances of that import with the target class.
  - Call `Polymod.removeImportAlias('full.class.Path')` to remove a previously assigned import alias.
  - Call `Polymod.blacklistImport('full.class.Path')` to throw an error whenever a scripted class attempts to import the chosen module.
- `loadMod()`, `unloadMod()`, `loadMods()`, and `unloadMods()` now return an array of ModMetadata for each of the mods that are loaded after the operation.
- Added the `skipDependencyErrors` parameter to `Polymod.init()`.
  - Defaults to `false`.
  - While this option is `true`, any dependency issues will cause a warning to be reported, and Polymod will skip the problematic mods and load the rest.
  - While this option is `false`, any dependency issues (missing dependencies, mismatched versions, or cyclical dependencies) will cause an error to be reported, and Polymod will initialize with NO mods loaded.
## Changed
- `thx.semver` has been added as a mandatory dependency Haxelib, replacing the existing Semantic Version code.
  - This provides full support for the features of [node-semver](https://github.com/npm/node-semver) when specifying version rules.
- Updated `openfl` sample to showcase dependency features.
  - `mod2` now has a mandatory dependency on `mod1`.
  - Added a button to showcase the difference when `skipDependencyErrors` changes.
- `Polymod.scan()` has been refactored.
  - `scan()` now has two modes; the first, used when a parameter object is provided, uses the modRoot and fileSystem given.
    - This will supersede the modRoot and fileSystem that was used for `Polymod.init()`.
  - The second mode, used when a parameter object is not provided, utilizes the filesystem created in `Polymod.init()`.
    - If you want to scan the modlist before loading mods, you can initialize Polymod with an empty modlist before scanning, then use `loadMods()` to reinitialize with additional mods.
    - If no parameters are provided but `init()` has not been called yet, an error will be thrown.
- Updated samples to use the `hmm` dependency management tool.
  - Install `hmm` via Haxelib, then run `hmm install` in a sample project to install project-local copies of all necessary dependencies with the correct version.
- `IFileSystem.scanMods()` has been refactored.
  - `scanMods` now takes an optional `apiVersionRule` parameter, and returns `Array<ModMetadata>`.
  - `scanMods` will now parse and return the mod metadata, rather than returning an array of mod IDs.
  - `scanMods` will now optionally filter to only mods which match the provided `apiVersionRule` (pass `null` to skip this).
- Reworked error codes for script-related exceptions and warnings.
## Removed
- Several deprecated and obsolete options and variables related to this update's changes have been removed.
  - Removed the `SemanticVersion` utility class.
  - Removed the `apiVersionMatch` option from PolymodConfig.
  - Removed the `POLYMOD_API_VERSION_MATCH` define.
  - Removed the `modVersion` parameter of `Polymod.init`
## Fixed
- Fixed several compilation issues with `hscriptPos` disabled.


## [1.6.0] - 2022-07-28
Not much in the way of new features for end users here, but some refactors resulted in breaking changes so this is labelled as a minor version rather than a bugfix version.
## Added
- Scripted classes now allow functions with up to 8 arguments, up from 4.
- Added the new `ErrorEx` and `PolymodPrinterEx` classes for more detailed and extensible error handling.
  - Added new error message when attempting to call a custom function on a scripted class improperly.
  - Added new error message when attempting to retrieve a custom variable on a scripted class improperly.
  - Added new error message when attempting to assign a custom variable on a scripted class improperly.
- New static function `Polymod.clearScripts()` clears all scripted classes and scripted functions. Useful for cleaning up before a script reload.
## Changed
- HScriptable has been split into two interfaces: HScriptable and HScriptedClass.
  - HScriptable is now used only for `@:hscript` annotations on scripted functions, and HScriptedClass is used for `@:hscriptClass` annotations to generate scripted classes.
  - These two interfaces are considered mutually exclusive, and only one should be used on a given class.
- Moved internal HScript classes to an `_internal` package.
## Fixed
- Refactored HScript-related macros for improved maintainability.
- Cached `Reflect.fields()` queries on PolymodScriptedClass proxies to improve performance.
- Fixed an issue where attempting to annotate `@:hscriptClass` on a class which utilized variables whose type is a function.
  - This now allows for FlxUIState to be scripted.
- Fixed an issue where the right-hand side of a variable assignment was being executed twice.
- Cleanup extraneous compile-time logging.


## [1.5.4] - 2022-07-16
This patch includes several major bug fixes and convenience improvements.
## Added
- Added a new error message which occurs when a script cannot locate a module you try to import.
  - If you encounter this message, make sure you typed the package name correctly, and make sure the module is exempt from Haxe's [Dead Code Elimination](https://haxe.org/manual/cr-dce.html) process.
## Fixed
- Fixed an issue where attempting to annotate `@:hscriptClass` on a class which utilized nested type parameters would fail to compile.
  - This now allows for FlxState and FlxSubState to be scripted, among other things.
- Fixed an issue where, if a function in a scripted class calls another function within that class, the local variable scope is destroyed.
- Fixed a compilation issue which occurs when `hscriptPos` is not enabled (`hscript.Error has no field line`)
  - Line numbers will now display as `#???` by default. To enable line numbers on script errors (highly recommended), add `<haxedef name="hscriptPos" value="true" />` to your `project.xml` file.
## Known Issues
- A build error `hscript.Interp has no field setVar` may occur. If this happens, make sure you are using the latest version of HScript, version 2.5.0.


## [1.5.3] - 2022-05-18
Lots of tiny bug fixes and several new utilities. Overall a better experience if you're debugging a tricky script.
## Added
- Added the following utility functions to scripted classes.
  - `scriptCall(methodName, [...args])`: Calls a given function from a scripted class with the given arguments.
  - `scriptGet(fieldName)`: Gets the value of a given field from a scripted class.
  - `scriptSet(fieldName, value)`: Sets the value of a given field in a scripted class.
  - Note that these functions are only necessary when the field is defined on the scripted class itself. Functions and fields defined on the superclass will be accessible automatically.
- Added the `Polymod.reload()` function.
  - This function will reload Polymod, with the same modlist and parameters as the last time you initialized.
- Added the `iconPath` attribute to the ModMetadata class.
  - This provides the full path of the mod's icon, if available.
- Added a stub backend for the Ceramic framework.
## Changed
- Drastically improved error logging for scripted classes, with the new `SCRIPT_PARSE_ERROR` and `SCRIPT_EXCEPTION` error codes.
- Scripted functions now use the scripted class interpreter; this provides improved error logging in some cases.
## Fixed
- Improved error handling for certain scripts.
- Fixed a bug where Polymod would mutate the mod directory list (fixes a bug with `loadMod()` and `unloadMod()`).
- Improved compatibility with build macros, especially when building for HTML5.
- Fixed a compatibility issue with older versions of Haxe (syntax error in PolymodFileSystem).
# Known Issues
- Passing a function of a scripted class as an argument (for example, when used as a sort function) clears all the variables in the local scope.
  - As a workaround, define and use an anonymous function instead.


## [1.5.2] - 2022-03-01
A small bug fix update.
### Fixed
- Fixed a bug where scripted classes would fail while attempting to import and use an enum.
- Standardized code style across several files.


## [1.5.1] - 2022-02-25
A large number of bug fixes for scripted classes.
### Changed
- The `dirs` parameter of Polymod is now optional. This is useful if Polymod is only used for localization.
- Reduced the amount of compile-time logging created by scripted classes.
### Removed
- Removed an unused PolymodErrorCode.
### Fixed
- Fixed a bug where scripted classes would fail to build when encountering fields marked with `@:generic`.
  - These fields are now skipped completely (and cannot be overridden by scripted classes).
- Fixed a bug where scripted classes would fail to build when encountering arguments or return types using a type parameter.
- Fixed a bug where scripted classes would override functions with the return type `Void` with a function that attempts to return `null`.
- Fixed a bug where scripted classes did not properly support overriding functions with optional arguments.
- Fixed a bug related to using macros while using the FlixelBackend.
- Fixed a bug where the library would not build without the `hscript-ex` library installed (the library is no longer required).


## [1.5.0] - 2022-02-22
### Added
- Added new functionality which allows for parsing and instantiation of classes defined in scripts.
  - These scripted classes can extend existing classes or even other scripted classes.
  - See [Scripted Classes](https://polymod.io/docs/scripted-classes) for more information.
- Incorporated the functionality of `hscript-ex` into Polymod.
### Removed
- The `POLYMOD_USE_HSCRIPTEX` flag has been made redundant. A fork of `hscript-ex` is now bundled into Polymod.


## [1.4.3] - 2022-02-18
### Fixed
- OpenFLBackend no longer breaks when you are using the main version of OpenFL.


## [1.4.2] - 2022-02-06
Version 1.4.2 includes a large number of bug fixes and tweaks to improve reliability.
### Added
- Added the optional `assetsPrefix` option to the `frameworkParams`.
  - Use this if your project's `assets/` folder uses a different name.
- Added a new Flixel sample project which ensures cache clearing when reloading mods.
- Added several convenience functions to handle loading and unloading of mods at runtime.
  - These convenience functions perform the proper steps to reload Polymod. Note you may need to call `clearCache()` depending on your framework and your app's current state.
  - `loadMod()` and `loadMods()` enables an individual (or multiple) mods, by re-initializing the framework with the appropriate mods enabled.
  - `unloadMod()` and `unloadMods()` disables an individual (or multiple) mods, by re-initializing the framework with the appropriate mods disabled.
  - `unloadAllMods()` disables all mods, by re-initializing the framework with no mods enabled.
    - Localized asset replacements will still work, but no user-defined mods will be loaded.
  - `disable()` fully disables Polymod, destroying the asset handler.
    - Neither user-defined mods nor localized asset replacements will work until you call `init()` again.
### Changed
- Added additional testing to the `openfl_firetongue` sample.
  - `mod5` now loads a different image depending on the selected locale.
- Performed many internal code style improvements (please use template strings)
- Improvements to documentation
  - Renamed and cleaned up the `Localization` page (formerly known as `Translation`)
  - Added a section to the `Localization` page describing its partial support (only available in Lime/OpenFL/Flixel as of this update).
### Fixed
- Fixed several issues that stopped the Flixel backend from working. It's finally actually working I swear check the sample.
- Fixed several bugs related to asset retrieval.
- Fixed a bug where debug printing would sometimes not enable.
- Fixed a bug where the project would not build if Firetongue was not installed.
- Fixed several issues with the HEAPS sample (seriously was it ever working?).
### Removed
- Temporarily disabled the `HScript-EX` feature.
  - Additional work to implement the scripted class functionality is required.
- REMOVED the existing modpack functionality (based on the `_polymod_pack.txt` file).
  - This will be replaced with a revamped system for modpacks in the future.
- REMOVED the documentation associated with modpacks.
### Known Issues
- The `openfl_firetongue` sample mod which implements an additional language is currently broken.


## [1.4.1] - 2022-01-20
### Changed
- Added additional codedocs for each error code.
### Fixed
- Fixed a compile bug for Flixel backends.
- Fixed a bug where embedded default assets would not load properly.


## [1.4.0] - 2022-01-17
This release marks the migration of the project documentation to [polymod.io](https://polymod.io), a new website for the project hosted by Github Pages.
### Added
- Added a new Github Pages site for documentation.
  - This page is automatically generated using the `master` branch, with the Jekyll project located at `/docs/`.
- Added a new logo for the library.
- Added FireTongue integration for asset localization.
  - This incredibly powerful feature allows you to pass a FireTongue instance to Polymod, which will allow loading assets from the locale folder. This allows for locales to override not just strings, but also data files and even audio/visual assets, just by using your framework's asset management system.
  - For example, when the locale is set to `en-US`, `openfl.Assets.getImage("images/billboard.png")` can return a default image, or a custom image when the locale is `pt-BR`.
  - This not only allows developers to translate audio or graphics with almost no effort, but also allows mods to translate audio and graphics of the base game, or EVEN OTHER MODS.
  - With the existing features of Polymod, mods should also be able to reasonably append new locales to the manifest, without requiring the developers to modify the base game.
- Added a new compile definition: `POLYMOD_API_VERSION_MATCH`
  - This allows you to define how strictly mods must match when loading.
  - `NONE` matches any version, `MATCH_MAJOR` requires the major version to match, `MATCH_MINOR` requires the minor version to match, and `MATCH_PATCH` requires the patch version to match.
  - This defaults to `MATCH_PATCH` to prevent breaking changes, but you should probably update this to at least `MATCH_MINOR` to reduce strain on your mod developers.
- Added a new compile definition: `POLYMOD_USE_HSCRIPTEX`
  - This *EXPERIMENTAL* option allows you to replace the default hscript parser with [hscript-ex](https://github.com/ianharrigan/hscript-ex), which provides support for classes.
- Added the new `FlixelBackend` backend.
  - This backend provides additional HaxeFlixel-specific fixes to the OpenFLBackend.
  - Added `FLIXEL` as a Framework value to manually select this backend.
  - Updated the framework detector to use the `FlixelBackend` over the `OpenFLBackend` when HaxeFlixel is being used.
- Added a new function, `Polymod.clearCache()`, which triggers the backend to clear any cached assets from memory.
  - This is useful if you want to ensure assets reload after a modlist or locale change.
- Improved the Mod Metadata format with new and useful attributes.
  - These changes are backwards compatible; new fields are optional, and changed fields still support the existing format.
  - Added the `homepage` attribute to allow mods to provide a URL.
  - Added the `contributors` attribute to provide a list of contributors.
    - Each contributor is an object with the following keys: `name`, `role`, `email`, `url`.
    - New applications are encouraged to use this attribute over the `author` attribute where possible.
- Added a new sample demonstrating usage with FireTongue.
### Changed
- Deprecated the `author` attribute in favor of the `contributors` attribute.
  - The `author` attribute is still supported for backwards compatibility.
  - Retrieving `author` when `contributors` is defined will return the name of the first contributor.
- Improved compile-time error output for when `@:hscript({context})` receives an invalid value.
- Changed the `openfl_hscript` sample to demonstrate retrieving and calling one or more functions from a single script file.
- Cleaned up samples by removing unnecessary project configuration.
### Fixed
- Fixed a crash bug which occurred when LimeBackend was used without a `frameworkParams` argument.
- Fixed a bug where `MOD_LOAD_PREPARE` and `MOD_LOAD_DONE` were showing as errors rather than notices.


## [1.3.1] - 2021-12-05
### New Contributors
- @Cheemsandfriends made their first contribution in https://github.com/larsiusprime/polymod/pull/75
### Added
- All compile defines can now also be edited at runtime.
  - For example, you can enable Debug logging in code by using `PolymodConfig.debug = true;`
  - If you use these to set asset library locations, etc., be sure to set them before instantiating any classes which utilize script files.
- Added a config option to customize the mod append folder.
  - Modify this option by adding `POLYMOD_APPEND_FOLDER` as a compile define, or by setting `PolymodConfig.appendFolder` in your code.
  - Defaults to `_append` for backwards compatibility.
- Added a config option to customize the mod merge folder.
  - Modify this option by adding `POLYMOD_MERGE_FOLDER` as a compile define, or by setting `PolymodConfig.mergeFolder` in your code.
  - Defaults to `_merge` for backwards compatibility.
- Added a config option to customize the mod metadata file.
  - Modify this option by adding `POLYMOD_MOD_METADATA_FILE` as a compile define, or by setting `PolymodConfig.modMetadataFile` in your code.
  - Defaults to `_polymod_meta.json` for backwards compatibility.
- Added a config option to customize the mod icon file.
  - Modify this option by adding `POLYMOD_MOD_ICON_FILE` as a compile define, or by setting `PolymodConfig.modIconFile` in your code.
  - Defaults to `_polymod_icon.png` for backwards compatibility.
- Added a config option to customize the mod pack definition file.
  - Modify this option by adding `POLYMOD_MOD_PACK_FILE` as a compile define, or by setting `PolymodConfig.modPackFile` in your code.
  - Defaults to `_polymod_pack.txt` for backwards compatibility.
- Added a config option to customize the ignore list for Polymod mod files.
  - Modify this option by adding `POLYMOD_MOD_IGNORE` as a compile define (use a comma separated list), or by setting `PolymodConfig.modIgnoreFiles` in your code (use an `Array<String>`).
  - Defaults to `LICENSE.txt,ASSET_LICENSE.txt,CODE_LICENSE.txt` for backwards compatibility.
- Added `optional` as an `@:hscript` parameter.
  - This suppresses the error thrown when a script file is missing.
### Changed
- Missing scripts are now handled gracefully rather than throwing an unhandled missing asset exception.
  - Added a debug print call when the script is missing but `optional` is set to `true`.
### Fixed
- Fixed a bug where scripted function that define a `pathName` function fail to retrieve the script.
- Fixed compilation errors when using the HEAPS backend.
  - The HEAPS sample now compiles and runs without errors.
- Fixed a deprecation warning in the CSV.hx file.


## [1.3.0] - 2021-11-18
This release marks the transition to [Eric Myllyoja](https://github.com/MasterEric) as the lead maintainer for the repository.
This release is backwards compatible with 1.0.0 as no breaking changes have been made.
### Added
- Added the `NodeFileSystem` class and `OpenFLWithNodeBackend`, for use with projects built in HTML5 for use with Electron.
  - Provided by [TamarCurry](https://github.com/MasterEric/polymod/pull/35).
- The `@:hscript` annotation can now be defined on classes and interfaces.
  - Defining a `@:hscript` annotation on a class or interface will add the constants provided to them to the context of any script functions of any of that class's children.
    - For example, `@:hscript(Std, Math)` on a class will allow any of that class's script functions to access `Std` and `Math` from the context as though they had defined them, without having to manually define these values for each individual function.
  - These values are parsed recursively, so any superclass, supersuperclass, interfaces of those classes, etc. will also be added to the context.
  - Updated the `openfl_hscript` sample to demonstrate this new syntax.
- The `@:hscript` annotation can now be defined as a parameter object.
  - This allows for additional types of configuration to be passed, aside from the script context.
  - Parameter objects can now be passed when using `@:hscript` on a class or interface.
    - Parameters are defined recursively, and values defined on a superclass or interface will be overridden by child classes.
    - The exception is the `context` parameter, which merges the provided contexts together.
  - If an identifier is provided in the annotation on a parent class or interface, the identifier need not necessarily be defined in the upper context.
      - For example, an interface can require that the variable `scriptPath` be included in the context or used as the script path name, without defining that variable itself, as long as any implementing classes that include a script function define that variable.
  - Updated the `openfl_hscript` sample to demonstrate this new syntax.
- Added `context` as an `@:hscript` parameter.
  - This achieves the existing functionality of providing constants to the script context.
  - Example: `@:hscript({context: [Std, Math]})`
- Added `cancellable` as an `@:hscript` parameter.
  - This allows for a script to be cancelled by the user. Defaults to `false`.
    - A new function `cancel()` is added to the context, which can be used to cancel the execution of the rest of the provided script body.
    - For example, you can add `@:hscript({cancellable: true})` to allow users to cancel an event before you perform an action.
  - Example: `@:hscript({context: [Std, Math], cancellable: true})`
- Added `pathName` as an `@:hscript` parameter.
  - This allows for a script to specify the specific pathname to access.
    - This ignores the `POLYMOD_ROOT_PATH` and `POLYMOD_USE_NAMESPACE` settings.
    - The value of `POLYMOD_SCRIPT_EXT` is still appended to the final path.
  - Example: `@:hscript({context: [Std, Math], pathName: "assets/scripts/initBee"})`
- The `pathName` parameter can now use an identifier. This allows for the pathname to be defined dynamically by the object.
  - If a constant is provided, the value is used as the pathname.
    - Example: `@:hscript({context: [Std, Math], pathName: "assets/scripts/initBee"})`
  - If an identifier is provided, the value of that identifier is accessed at the time the function is called.
    - Example: `@:hscript({context: [Std, Math], pathName: getScriptName})`
    - If the resulting value is a string constant, that value is used as the path.
    - If the resulting value is a Function, it will be called and the return value will be used as the path.
- Added `runBefore` as an `@:hscript` parameter.
  - This allows for a script's function body to be called before the script, rather than after. Defaults to `false`.
  - Incompatible with the `cancellable` parameter.
  - Example: `@:hscript({context: [Std, Math], runBefore: true})`
### Fixed
- Fixed a bug where defining `@:hscript` annotations on a parent class or interface would not pass the values down to the child function.


## [1.2.0] - 2021-11-04
### Added
- Added several new compile defines to change the behavior of Polymod
  - `POLYMOD_ROOT_PATH`: Defines the base path from which scripts should be accessed.
  - `POLYMOD_USE_NAMESPACE`: If true, scripts are located in a folder based on the classpath.
    - For example, the script `com.polymod.test#init` will be located at `/data/com/polymod/test/init.txt`.
  - `POLYMOD_SCRIPT_EXT`: Defines the file extension used by all Polymod scripts.
    - This defaults to `.txt` for backwards compatibility, but should be changed to `.hscript` to improve integration with IDEs.
  - `POLYMOD_SCRIPT_LIBRARY`: Defines the asset library used by all Polymod scripts.
    - This defaults to `default`, which should be fine for Lime projects which only utilize the default asset library.
  - Set these values using either of the following methods:
    - For Haxe projects, add something like `-D POLYMOD_SCRIPT_EXT=.hscript` to your Haxe compiler arguments or `hxml`.
    - For Lime projects, add something like `<haxedef name="POLYMOD_SCRIPT_EXT" value=".hscript" />` to your `project.xml`.
- Added the new variable `script_variables`, accessible after the execution of a scripted function.
  - Similar to `script_result`, which provides the return value of the script, and `script_error`, which outputs the error provided by the script, `script_variables` provides access to the named variables created by the script's local scope.
  - One use case for this is to allow a single script to define several named functions, which can be retrieved and stored to use later.


## [1.1.0] - 2021-09-25
### New Contributors
* @MasterEric made their first contribution in https://github.com/larsiusprime/polymod/pull/34
### Added
- Added several new informational error codes to `onError`:
  - `MOD_LOAD_PREPARE`: Called when Polymod is about to load a given mod.
  - `MOD_LOAD_DONE`: Called when Polymod has successfully finished loading a given mod. Useful for logging.
  - `MOD_LOAD_FAIL`: Called when Polymod has failed to load a given mod.
- Fully abstracted the file system and made it a parameter, similar to `IBackend`.
  - This allows users to implement and utilize their own custom file system class.
  - Example: `Polymod.init({customFileSystem: CustomFileSystem})` given a class `CustomFileSystem` which implements `IFileSystem`.
- Added several video file types to the list of default file extensions.
  - Added `.mov`, `.mp4`, `.avi`, `.mkv`, and `.webm`.
### Fixed
- Performed HaxeFormatter cleanup on all source files.
- Fixed a crash when old projects which used multiple asset libraries were not specifying `frameworkParams`.
  - This fix is required for users attempting to build [Friday Night Funkin'](https://github.com/ninjamuffin99/Funkin/) or derivatives.


## [1.0.0] - 2021-09-15
The repository as it existed on 2020-09-15.
### Added
- All basic functionality.
### Changed
- Fixed support for Lime projects utilizing multiple asset libraries.
### Known Issues
- A crash may occur when old projects (which do not specify `frameworkParams.assetLibraryPaths`) are run in this version.
