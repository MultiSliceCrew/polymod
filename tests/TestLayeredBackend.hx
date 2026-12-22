package tests;

import haxe.io.Bytes;
import polymod.Polymod.FrameworkParams;
import polymod.PolymodAssets.PolymodAssetType;
import polymod.backends.StubBackend;

class TestLayeredBackend extends StubBackend
{
  override public function init(?params:FrameworkParams):Bool
  {
    return true;
  }

  override public function exists(id:String):Bool
  {
    return polymodLibrary.check(id);
  }

  override public function getBytes(id:String):Null<Bytes>
  {
    return polymodLibrary.check(id) ? polymodLibrary.fileSystem.getFileBytes(polymodLibrary.file(id)) : null;
  }

  override public function getText(id:String):Null<String>
  {
    var bytes = getBytes(id);
    return bytes == null ? null : polymodLibrary.mergeAndAppendText(id, bytes.toString());
  }

  override public function list(?type:PolymodAssetType):Array<String>
  {
    return polymodLibrary.listModFiles(type);
  }
}
