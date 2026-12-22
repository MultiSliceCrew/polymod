package tests.moved;

@:keep
class MovedTools
{
  public static var level:Int = 5;

  public static function twice(value:Int):Int
  {
    return value * 2;
  }
}

@:keep
class MovedHelper
{
  public var value:Int;

  public function new(value:Int)
  {
    this.value = value;
  }
}

enum MovedMood
{
  HAPPY;
  SAD(reason:String);
}

enum abstract MovedSize(Int) from Int to Int
{
  var SMALL = 1;
  var BIG = 9;
}
