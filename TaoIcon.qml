import QtQuick
import QtQuick.Shapes

// The taijitu, the mark of the Tao, drawn with straight lines: a hexagon in
// place of the circle, and two half-size hexagons in place of the two lobes,
// so the line between the halves runs along their sides. Two halves that
// turn into each other, as the two layouts do. Drawn on a 24 x 24 grid and
// scaled to the icon size.
Item {
  id: root

  property real iconSize: 18
  property color color: "white"

  // The drawing with its line width is 21.75 of the grid high, from 1.125;
  // it is scaled to fill the icon.
  readonly property real unit: iconSize / 21.75

  width: iconSize
  height: iconSize
  implicitWidth: iconSize
  implicitHeight: iconSize

  Shape {
    x: -1.125 * root.unit
    y: -1.125 * root.unit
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
      joinStyle: ShapePath.MiterJoin
      PathSvg { path: "M12 2 L20.66 7 L20.66 17 L12 22 L3.34 17 L3.34 7 Z" }
    }

    // The filled half with its eye left open, and the eye of the open half.
    ShapePath {
      strokeColor: "transparent"
      strokeWidth: 0
      fillColor: root.color
      fillRule: ShapePath.OddEvenFill
      PathSvg { path: "M16.33 4.5 L20.66 7 L20.66 17 L12 22 L7.67 19.5 L7.67 14.5 L12 12 L16.33 9.5 Z M12 15 L13.73 16 L13.73 18 L12 19 L10.27 18 L10.27 16 Z M12 5 L13.73 6 L13.73 8 L12 9 L10.27 8 L10.27 6 Z" }
    }
  }
}
