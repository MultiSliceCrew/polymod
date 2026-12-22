package tests.moved;

import polymod.hscript.HScriptedClass;

@:hscriptClass
class MovedStage extends tests.Stage implements HScriptedClass {}

@:keep
class MovedSecret
{
  public static function secret():String
  {
    return "secret";
  }
}
