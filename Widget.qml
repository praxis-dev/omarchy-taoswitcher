import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The bar icon of taoswitcher. The work is done inside Hyprland by
// taoswitcher.lua; this widget loads it there with bin/taoswitcher-load, at
// start, after a change of settings and after every Hyprland config reload,
// and opens a panel with the on/off switch on a click.
Panel {
  id: root
  moduleName: "praxis-dev.taoswitcher"
  ipcTarget: "praxis-dev.taoswitcher"
  manageIpc: false

  // The switch answers at once; `chosen` holds the new value until the
  // settings file has caught up with it.
  readonly property bool saved: root.setting("enabled", true) !== false
  property var chosen: null
  readonly property bool active: chosen !== null ? chosen : saved
  onSavedChanged: chosen = null

  readonly property bool instant: root.setting("instant", true) !== false
  readonly property bool monitor: root.setting("monitor", false) === true
  readonly property string exclude: String(root.setting("exclude", "keepassxc") || "")
  readonly property string script: decodeURIComponent(
    String(Qt.resolvedUrl("bin/taoswitcher-load")).replace(/^file:\/\//, ""))
  readonly property var command: {
    var args = [script, "--exclude", exclude]
    if (!active) args.push("--off")
    if (!instant) args.push("--no-instant")
    if (monitor) args.push("--monitor")
    return args
  }

  // What the loader last said: "on us=en ru=ru", "single", or nothing.
  property string report: ""
  property bool failed: false
  readonly property bool single: report === "single"
  // [{ layout: "us", language: "en" }, ...]; language "" when none is known.
  readonly property var layouts: {
    var rows = []
    var parts = report.split(" ")
    for (var i = 2; i < parts.length; i++) {
      var pair = parts[i].split("=")
      if (pair.length === 2) rows.push({ layout: pair[0], language: pair[1] === "-" ? "" : pair[1] })
    }
    return rows
  }
  readonly property bool working: active && !single && !failed

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function setActive(on) {
    if (on === active) return
    chosen = on
    save.command = ["omarchy", "bar", "set", root.moduleName, "enabled", on ? "true" : "false", "--json"]
    save.running = true
  }

  // Loads taoswitcher into Hyprland with the settings as they are now. A load
  // asked for while one runs is done when that one has finished.
  property bool again: false
  function load() {
    if (loader.running) {
      again = true
      return
    }
    loader.command = command
    loader.running = true
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Component.onCompleted: load()
  onCommandChanged: load()
  onOpenedChanged: if (opened) {
    Qt.callLater(function() { if (panel.loadedContent) panel.loadedContent.forceActiveFocus() })
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      // A reload throws away what was loaded into Hyprland's Lua, and may
      // have changed the layouts.
      if (event && String(event.name) === "configreloaded") root.load()
    }
  }

  Process {
    id: loader
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.report = String(text || "").trim().split("\n").pop().slice(0, 400)
    }
    onExited: function(code) {
      root.failed = code !== 0
      if (root.again) {
        root.again = false
        root.load()
      }
    }
  }

  Process { id: save }

  ShellIpc {
    target: root.ipcTarget
    function open(): void { root.open() }
    function close(): void { root.close() }
    function toggle(): void { root.toggle() }
    function on(): string { root.setActive(true); return "on" }
    function off(): string { root.setActive(false); return "off" }
    function flip(): string { root.setActive(!root.active); return root.active ? "on" : "off" }
    function reload(): string { root.load(); return "loading" }
    function state(): string {
      return JSON.stringify({ on: root.active, working: root.working, failed: root.failed, report: root.report })
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    iconComponent: Component {
      Item {
        TaoIcon {
          x: (parent.width - width) / 2
          y: (parent.height - height) / 2
          iconSize: button.iconSize
          color: button.active && button.useActiveColor ? button.activeColor : button.foreground
        }
      }
    }
    dimmed: !root.working
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.RightButton) root.setActive(!root.active)
      else root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(360))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(420))

    content: PanelKeyCatcher {
      implicitHeight: column.implicitHeight
      anchors.fill: parent
      onActivateRequested: root.setActive(!root.active)
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Column {
        id: column
        width: parent.width
        spacing: Style.space(12)

        Item {
          id: header
          width: parent.width
          implicitHeight: hero.implicitHeight
          // The hero's trailingControl resolves `root` to PanelHero, so it
          // reaches the widget through this item.
          readonly property bool on: root.active
          readonly property string hint: root.active ? strings.t("turnOff") : strings.t("turnOn")
          function flip() { root.setActive(!root.active) }

          PanelHero {
            id: hero
            width: parent.width
            title: strings.t("title")
            meta: root.failed ? strings.t("state.failed")
              : root.single ? strings.t("state.single")
              : root.active ? strings.t("state.on") : strings.t("state.off")
            foreground: root.foreground
            fontFamily: root.fontFamily
            iconOpacity: root.working ? 1.0 : 0.5
            iconComponent: Component {
              TaoIcon {
                iconSize: Style.font.display
                color: hero.foreground
              }
            }

            trailingControl: Component {
              ToggleSwitch {
                id: power
                checked: header.on
                hasCursor: true
                foreground: hero.foreground
                onToggled: header.flip()

                PanelToolTip {
                  visible: power.containsMouse
                  text: header.hint
                  fontFamily: hero.fontFamily
                }
              }
            }
          }
        }

        Repeater {
          model: [strings.t("about"), strings.t("undo"), strings.t("convert")]

          Text {
            required property string modelData
            textFormat: Text.PlainText
            width: column.width
            text: modelData
            color: Qt.darker(root.foreground, 1.55)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }
        }

        Column {
          width: parent.width
          spacing: Style.space(4)
          visible: root.layouts.length > 0

          Text {
            textFormat: Text.PlainText
            text: strings.t("layouts")
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.bold: true
          }

          Repeater {
            model: root.layouts

            Text {
              required property var modelData
              textFormat: Text.PlainText
              width: column.width
              // "us  en": the layout and the language it is read as.
              text: modelData.layout + "  " + (modelData.language || strings.t("language.none"))
              color: modelData.language ? root.foreground : Qt.darker(root.foreground, 1.55)
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }
          }
        }
      }
    }
  }
}
