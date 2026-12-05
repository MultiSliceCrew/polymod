package polymod.util;

#if lime
import lime.graphics.Image;
import lime.math.Rectangle;
import lime.math.Vector2;

/**
 * Draws mod images over base images, growing the canvas when the overlay is bigger.
 */
class ImageCompose
{
  public static function overlay(base:Image, top:Image, x:Int = 0, y:Int = 0, replace:Bool = false):Image
  {
    if (base == null) return top;
    if (top == null) return base;

    final width = Std.int(Math.max(base.width, x + top.width));
    final height = Std.int(Math.max(base.height, y + top.height));
    var result = base;

    if (width != base.width || height != base.height)
    {
      result = new Image(null, 0, 0, width, height, 0x00000000);
      result.copyPixels(base, new Rectangle(0, 0, base.width, base.height), new Vector2(0, 0));
    }
    else
    {
      result = base.clone();
    }

    if (replace)
    {
      result.fillRect(new Rectangle(x, y, top.width, top.height), 0x00000000);
      result.copyPixels(top, new Rectangle(0, 0, top.width, top.height), new Vector2(x, y));
    }
    else
    {
      result.copyPixels(top, new Rectangle(0, 0, top.width, top.height), new Vector2(x, y), null, null, true);
    }
    return result;
  }
}
#end
