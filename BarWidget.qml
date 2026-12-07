import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Panel {
  id: root
  moduleName: "xpriella.notify-tts"
  manageIpc: false

  property bool muted: false
  property int volume: 80
  property int speed: 100
  property bool toggleAvailable: true

  readonly property string iconText: "󰔊"
  readonly property string modeText: muted ? "Off" : "On"
  readonly property string statusText: toggleAvailable
    ? "Modo: " + modeText + " · " + volume + "% · " + speed + "% vel."
    : "notify-tts-toggle no encontrado"
  readonly property string home: Quickshell.env("HOME")
  readonly property string muteFile: home + "/.cache/notify-tts.muted"
  readonly property string volFile: home + "/.cache/notify-tts.volume"
  readonly property string speedFile: home + "/.cache/notify-tts.speed"
  readonly property string toggleCmd: home + "/.local/bin/notify-tts-toggle"

  implicitWidth: vertical ? root.barSize : button.implicitWidth
  implicitHeight: vertical ? button.implicitHeight : root.barSize

  function clampVolume(v) {
    var n = Number(v)
    if (!isFinite(n)) n = 80
    n = Math.round(n)
    if (n < 0) n = 0
    if (n > 100) n = 100
    return n
  }

  function clampSpeed(v) {
    var n = Number(v)
    if (!isFinite(n)) n = 100
    n = Math.round(n)
    if (n < 50) n = 50
    if (n > 200) n = 200
    return n
  }

  function readStatus() {
    muteCheck.running = true
  }

  function runToggle(arg) {
    if (!root.toggleAvailable) return
    var cmd = [root.toggleCmd]
    if (arg !== undefined && arg !== null && String(arg) !== "") cmd.push(String(arg))
    Quickshell.execDetached(cmd)
    refreshTimer.restart()
  }

  function setVolume(v) {
    var n = clampVolume(v)
    root.volume = n
    runToggle(n)
  }

  function setSpeed(v) {
    var n = clampSpeed(v)
    root.speed = n
    runToggle("speed:" + n)
  }

  function toggleMute() {
    runToggle("")
  }

  onOpenedChanged: {
    if (opened) readStatus()
  }

  Component.onCompleted: {
    toggleProbe.running = true
    readStatus()
  }

  // Refresh after external script updates files; no polling loop.
  Timer {
    id: refreshTimer
    interval: 200
    repeat: false
    onTriggered: root.readStatus()
  }

  Process {
    id: toggleProbe
    command: ["test", "-x", root.toggleCmd]
    onExited: function(code) {
      root.toggleAvailable = (code === 0)
    }
  }

  // Mute state checked on events only (start/open/toggle), not polled.
  Process {
    id: muteCheck
    command: ["test", "-f", root.muteFile]
    onExited: function(code) {
      root.muted = (code === 0)
    }
  }

  FileView {
    id: volView
    path: root.volFile
    printErrors: false
    watchChanges: true
    onFileChanged: reload()
    onLoaded: {
      var raw = String(text() || "").trim()
      root.volume = root.clampVolume(raw === "" ? 80 : raw)
    }
    onLoadFailed: {
      root.volume = 80
    }
  }

  FileView {
    id: speedView
    path: root.speedFile
    printErrors: false
    watchChanges: true
    onFileChanged: reload()
    onLoaded: {
      var raw = String(text() || "").trim()
      root.speed = root.clampSpeed(raw === "" ? 100 : raw)
    }
    onLoadFailed: {
      root.speed = 100
    }
  }

  BarIconButton {
    id: button
    anchors.centerIn: parent
    width: root.vertical ? root.barSize : implicitWidth
    height: root.vertical ? implicitHeight : root.barSize
    bar: root.bar
    text: root.iconText
    tooltipText: root.statusText

    onPressed: function(buttonCode) {
      if (buttonCode === Qt.RightButton) root.toggleMute()
      else root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(300))
    contentHeight: panel.fittedContentHeight(content.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent

      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      Keys.onPressed: function(event) {
        if (event.key === Qt.Key_M) {
          root.toggleMute()
          event.accepted = true
        } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Down) {
          root.runToggle("down")
          event.accepted = true
        } else if (event.key === Qt.Key_Right || event.key === Qt.Key_Up) {
          root.runToggle("up")
          event.accepted = true
        }
      }

      Column {
        id: content
        width: parent.width
        spacing: Style.space(10)

        PanelSectionHeader {
          text: "VOZ NOTIFICACIONES"
          foreground: root.bar ? root.bar.barForeground : Commons.Color.foreground
          fontFamily: root.bar ? root.bar.fontFamily : Style.font.family
        }

        Toggle {
          width: parent.width
          label: "Modo"
          description: root.modeText
          checked: !root.muted
          foreground: root.bar ? root.bar.barForeground : Commons.Color.foreground
          fontFamily: root.bar ? root.bar.fontFamily : Style.font.family
          onClicked: root.toggleMute()
        }

        Text {
          textFormat: Text.PlainText
          text: "Volumen · " + root.volume + "%"
          color: Qt.darker(root.bar ? root.bar.barForeground : Commons.Color.foreground, 1.4)
          font.family: root.bar ? root.bar.fontFamily : Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: true
        }

        PanelSlider {
          id: volumeSlider
          width: parent.width
          bar: root.bar
          minimum: 0
          maximum: 100
          step: 5
          integer: true
          value: root.volume
          enabled: root.toggleAvailable
          Accessible.name: "Volumen de notificaciones por voz"
          onMoved: function(value) {
            root.volume = root.clampVolume(value)
          }
          onReleased: function(value) {
            root.setVolume(value)
          }
        }

        Text {
          textFormat: Text.PlainText
          text: "Velocidad · " + root.speed + "%"
          color: Qt.darker(root.bar ? root.bar.barForeground : Commons.Color.foreground, 1.4)
          font.family: root.bar ? root.bar.fontFamily : Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: true
        }
        PanelSlider {
          id: speedSlider
          width: parent.width
          bar: root.bar
          minimum: 50
          maximum: 200
          step: 5
          integer: true
          value: root.speed
          enabled: root.toggleAvailable
          Accessible.name: "Velocidad de lectura"
          onMoved: function(value) {
            root.speed = root.clampSpeed(value)
          }
          onReleased: function(value) {
            root.setSpeed(value)
          }
        }

        Text {
          visible: !root.toggleAvailable
          width: parent.width
          text: "Falta " + root.toggleCmd
          color: root.bar ? root.bar.urgent : Commons.Color.urgent
          font.family: root.bar ? root.bar.fontFamily : Style.font.family
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
        }
      }
    }
  }
}
