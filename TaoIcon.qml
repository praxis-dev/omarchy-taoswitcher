import QtQuick
import QtQuick.Shapes

// The taijitu, the mark of the Tao: two halves that turn into each other,
// as the two layouts do. Drawn on a 24 x 24 grid and scaled to the icon size.
Item {
  id: root

  property real iconSize: 18
  property color color: "white"

  // The drawing with its line width takes 21.5 x 21.5 of the grid, from
  // (1.25, 1.25); it is scaled to fill the icon.
  readonly property real unit: iconSize / 21.5

  width: iconSize
  height: iconSize
  implicitWidth: iconSize
  implicitHeight: iconSize

  Shape {
    x: -1.25 * root.unit
    y: -1.25 * root.unit
    width: 24
    height: 24
    scale: root.unit
    transformOrigin: Item.TopLeft
    preferredRendererType: Shape.CurveRenderer

    // The rim.
    ShapePath {
      strokeColor: root.color
      strokeWidth: 1.5
      fillColor: "transparent"
      PathSvg { path: "M2 12 a10 10 0 1 0 20 0 a10 10 0 1 0 -20 0" }
    }

    // The filled half with its eye left open, and the eye of the open half.
    ShapePath {
      strokeColor: "transparent"
      strokeWidth: 0
      fillColor: root.color
      fillRule: ShapePath.OddEvenFill
      PathSvg { path: "M12 2 A10 10 0 0 1 12 22 A5 5 0 0 1 12 12 A5 5 0 0 0 12 2 Z M10.2 17 a1.8 1.8 0 1 0 3.6 0 a1.8 1.8 0 1 0 -3.6 0 M10.2 7 a1.8 1.8 0 1 0 3.6 0 a1.8 1.8 0 1 0 -3.6 0" }
    }
  }
}
