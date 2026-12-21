import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import qs.Ui as Ui

Panel {
  id: app
  moduleName: "io.github.aayush9029.omaai"
  ipcTarget: "io.github.aayush9029.omaai"
  manageIpc: false

  property var snapshot: ({
    state: "stopped",
    running: false,
    ready: false,
    localUrl: "http://127.0.0.1:8080/v1",
    lanUrl: "",
    tailscaleUrl: "",
    ramUsedGiB: 0,
    ramTotalGiB: 0,
    gpuPercent: -1,
    vramUsedGiB: 0,
    vramTotalGiB: 0,
    model: "llama.cpp model",
    details: "GGUF · Vulkan"
  })
  property string lastError: ""
  property string actionError: ""
  property int desiredPower: -1
  property string requestedModel: ""
  property string cursor: ""
  readonly property var models: snapshot.models || []
  readonly property int modelCount: models.length
  readonly property int focusedModel: cursor.startsWith("model:") ? cursorOrder.indexOf(cursor) - 1 : -1
  readonly property var cursorOrder: {
    const items = ["power"]
    for (const entry of models) items.push("model:" + entry.id)
    if (running) items.push("restart")
    if (ready) items.push("open")
    if (snapshot.localUrl) items.push("local")
    if (snapshot.lanUrl) items.push("lan")
    if (snapshot.tailscaleUrl) items.push("tailscale")
    items.push("copy-key")
    return items
  }
  readonly property bool powerOn: desiredPower >= 0 ? desiredPower === 1 : running
  readonly property bool busy: actionProc.running || desiredPower >= 0
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  readonly property bool running: snapshot.running === true
  readonly property bool ready: snapshot.ready === true
  readonly property color foreground: Commons.Color.popups.text
  readonly property color muted: Qt.darker(foreground, 1.4)

  function commandFor(args) {
    return [String(settings.command || "omaai")].concat(args)
  }

  function refresh() {
    if (statusProc.running) return
    statusProc.command = commandFor(["status"])
    statusProc.running = true
  }

  function runAction(args) {
    if (busy) return
    actionError = ""
    if (args[0] === "start") desiredPower = 1
    else if (args[0] === "stop") desiredPower = 0
    else if (args[0] === "switch") requestedModel = args[1]
    actionProc.command = commandFor(args)
    actionProc.running = true
  }

  function canLoad(entry) {
    return ready && !busy && snapshot.modelState !== "loading" && entry.state !== "loaded"
  }

  function activate(key) {
    if (!cursorOrder.includes(key)) return
    if (key === "power") runAction([powerOn ? "stop" : "start"])
    else if (key.startsWith("model:")) {
      const entry = models.find(m => m.id === key.slice(6))
      if (entry && canLoad(entry)) runAction(["switch", entry.id])
    } else if (["local", "lan", "tailscale"].includes(key)) runAction(["copy-url", key])
    else runAction([key])
  }

  function stateText() {
    if (lastError !== "") return "OmaAI unavailable"
    if (desiredPower === 0) return "Turning off"
    if (desiredPower === 1) return "Turning on"
    if (snapshot.modelState === "loading") return "Model loading"
    if (requestedModel) return "Switching model"
    if (snapshot.modelState === "sleeping") return "Model asleep"
    if (snapshot.modelState === "failed") return "Model failed"
    if (ready && snapshot.router && snapshot.modelState !== "loaded") return "Server ready"
    if (ready) return "Model ready"
    if (running) return "Model loading"
    if (String(snapshot.state) === "failed") return "Model failed"
    return "Turned off"
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Component.onCompleted: refresh()
  onFocusedModelChanged: if (focusedModel >= 0 && opened) Qt.callLater(revealModel)
  onOpenedChanged: if (opened) {
    cursor = ""
    refresh()
    revealModel()
  }

  Timer {
    interval: app.requestedModel ? 750 : Math.max(1000, Number(settings.refreshIntervalMs || 3000))
    running: true
    repeat: true
    onTriggered: app.refresh()
  }

  Process {
    id: statusProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          app.snapshot = JSON.parse(String(text || "{}"))
          if (!actionProc.running) app.desiredPower = -1
          app.lastError = ""
        } catch (error) {
          app.lastError = "Invalid local AI response"
          if (!actionProc.running) app.desiredPower = -1
        }
      }
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: if (String(text || "").trim() !== "") app.lastError = String(text).trim()
    }
  }

  Process {
    id: actionProc
    stdout: StdioCollector { waitForEnd: true }
    stderr: StdioCollector { id: actionStderr; waitForEnd: true }
    onExited: function(exitCode) {
      app.requestedModel = ""
      if (exitCode !== 0) {
        app.desiredPower = -1
        app.actionError = String(actionStderr.text || "").trim() || "Action failed. Please try again."
      }
      app.refresh()
    }
  }

  IpcHandler {
    target: app.ipcTarget
    function open(): void { app.open() }
    function close(): void { app.close() }
    function toggle(): void { app.toggle() }
    function refresh(): string { app.refresh(); return "ok" }
    function load(): string { app.runAction(["start"]); return "ok" }
    function unload(): string { app.runAction(["stop"]); return "ok" }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: app.bar
    text: "✦"
    fontFamily: "JetBrainsMono Nerd Font"
    fontSize: Style.bar.iconFont * 1.8
    active: app.ready
    tooltipText: app.stateText()
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.MiddleButton) app.refresh()
      else app.toggle()
    }
  }

  function revealModel() {
    const index = focusedModel >= 0 ? focusedModel : models.findIndex(m => m.id === snapshot.model)
    if (index >= 0) modelList.positionViewAtIndex(index, ListView.Contain)
  }

  function moveCursor(delta) {
    const current = Math.max(0, cursorOrder.indexOf(cursor))
    modelGate.reset()
    cursor = cursorOrder[Math.max(0, Math.min(cursorOrder.length - 1, current + delta))]
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: app
    bar: app.bar
    open: app.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(380))
    contentHeight: panel.fittedContentHeight(content.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onMoveRequested: function(dx, dy) { app.moveCursor(dy || dx) }
      onTabRequested: function(direction) { app.moveCursor(direction) }
      onActivateRequested: app.activate(app.cursor || "power")
      onCloseRequested: app.close()

      Column {
        id: content
        width: parent.width
        spacing: Style.space(12)

        PanelHero {
          id: hero
          width: parent.width
          title: "OmaAI"
          meta: app.stateText()
          foreground: app.foreground
          fontFamily: app.fontFamily
          iconOpacity: app.powerOn ? 1 : 0.5
          iconComponent: Component {
            Text {
              text: "✦"
              color: app.foreground
              font.family: app.fontFamily
              font.pixelSize: Style.font.display
            }
          }
          trailingControl: Component {
            ToggleSwitch {
              id: powerSwitch
              checked: app.powerOn
              busy: app.desiredPower >= 0
              enabled: !app.busy
              foreground: app.foreground
              hasCursor: app.cursor === "power"
              onHovered: function(on) { if (on) app.cursor = "power" }
              onToggled: app.activate("power")
              PanelToolTip {
                visible: powerSwitch.containsMouse
                text: app.powerOn ? "Turn off · stays off after restart" : "Turn on · load at login"
                fontFamily: app.fontFamily
              }
            }
          }
        }

        PanelSeparator { foreground: app.foreground }

        ModelInfo {
          visible: app.modelCount === 0
          width: parent.width
          title: app.snapshot.model || "llama.cpp model"
          details: app.snapshot.details || "GGUF · Vulkan"
        }

        Column {
          visible: app.modelCount > 0
          width: parent.width
          spacing: Style.space(6)

          PanelSectionHeader {
            text: "MODELS (" + app.modelCount + ")"
            foreground: app.foreground
            fontFamily: app.fontFamily
          }
          ListView {
            id: modelList
            readonly property int rowHeight: Style.space(46)
            width: parent.width
            height: Math.min(count, 3) * rowHeight
            model: app.modelCount
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            onCountChanged: Qt.callLater(app.revealModel)
            ScrollIndicator.vertical: ScrollIndicator {}
            PointerMoveGate { id: modelGate; referenceItem: modelList }
            WheelScroll { flickable: modelList; stepHeight: modelList.rowHeight; gate: modelGate }

            delegate: ModelRow {}
          }
        }

        Column {
          width: parent.width
          spacing: Style.space(6)
          MetricRow {
            label: "Memory"
            value: Number(app.snapshot.ramUsedGiB || 0).toFixed(1) + " / " + Number(app.snapshot.ramTotalGiB || 0).toFixed(1) + " GiB"
          }
          MetricRow {
            label: "GPU"
            showMeter: true
            meterValue: Number(app.snapshot.gpuPercent) / 100
            value: Number(app.snapshot.gpuPercent) >= 0 ? Number(app.snapshot.gpuPercent) + "%" : "Unavailable"
          }
          MetricRow {
            label: "VRAM"
            value: Number(app.snapshot.vramTotalGiB) > 0 ? Number(app.snapshot.vramUsedGiB || 0).toFixed(1) + " / " + Number(app.snapshot.vramTotalGiB).toFixed(1) + " GiB" : "Unavailable"
          }
        }

        RowLayout {
          width: parent.width
          spacing: Style.space(8)
          NativeButton {
            Layout.fillWidth: true
            text: "Restart"
            iconText: "󰜉"
            action: "restart"
            enabled: app.running && !app.busy
          }
          NativeButton {
            Layout.fillWidth: true
            text: "Open chat"
            iconText: "󰖟"
            action: "open"
            enabled: app.ready && !app.busy
          }
        }

        PanelSeparator { foreground: app.foreground }
        PanelSectionHeader {
          text: "API ENDPOINTS"
          foreground: app.foreground
          fontFamily: app.fontFamily
        }
        Column {
          width: parent.width
          spacing: Style.space(4)
          EndpointRow { label: "This computer"; value: String(app.snapshot.localUrl || ""); endpoint: "local"; glyph: "󰍹" }
          EndpointRow { label: "Local network"; value: String(app.snapshot.lanUrl || ""); endpoint: "lan"; glyph: "󰈀" }
          EndpointRow { label: "Tailscale"; value: String(app.snapshot.tailscaleUrl || ""); endpoint: "tailscale"; glyph: "󰒍" }
        }
        PanelSeparator { foreground: app.foreground }
        NativeButton {
          width: parent.width
          text: "Copy API key"
          iconText: "󰌆"
          action: "copy-key"
          enabled: !app.busy
        }
        Text {
          visible: text !== ""
          width: parent.width
          textFormat: Text.PlainText
          text: app.actionError || app.lastError
          color: Commons.Color.urgent
          wrapMode: Text.Wrap
          font.family: app.fontFamily
          font.pixelSize: Style.font.caption
        }
      }
    }
  }

  component ModelInfo: Column {
    id: info
    required property string title
    required property string details
    property bool emphasize: false
    readonly property bool truncated: nameText.truncated
    spacing: Style.space(3)
    Text {
      id: nameText
      width: parent.width
      textFormat: Text.PlainText
      text: info.title
      color: app.foreground
      elide: Text.ElideMiddle
      font.family: app.fontFamily
      font.pixelSize: Style.font.body
      font.bold: info.emphasize
    }
    Text {
      visible: text !== ""
      width: parent.width
      textFormat: Text.PlainText
      text: info.details
      color: info.emphasize ? Qt.darker(app.foreground, 1.15) : app.muted
      elide: Text.ElideRight
      font.family: app.fontFamily
      font.pixelSize: Style.font.caption
    }
  }

  component ModelRow: CursorSurface {
    id: modelRow
    required property int index
    readonly property var entry: app.models[index] || {}
    readonly property string key: "model:" + entry.id
    width: modelList.width
    height: modelList.rowHeight
    foreground: app.foreground
    current: entry.state === "loaded"
    hasCursor: app.cursor === key

    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(10)
      spacing: Style.space(8)
      ModelInfo {
        id: modelInfo
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        title: modelRow.entry.id || ""
        details: modelRow.entry.details || ""
        emphasize: modelRow.current
      }
      Text {
        text: {
          if (modelRow.current) return "✓ Loaded"
          if (modelRow.entry.state === "loading") return "Loading"
          if (app.requestedModel === modelRow.entry.id) return "Queued"
          if (modelRow.entry.state === "failed") return "Retry"
          if (modelRow.entry.state === "sleeping") return "Wake"
          return "Load"
        }
        color: modelRow.current ? Commons.Color.accent : app.foreground
        font.family: app.fontFamily
        font.pixelSize: Style.font.caption
      }
    }
    MouseArea {
      id: modelMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: app.canLoad(modelRow.entry) ? Qt.PointingHandCursor : Qt.ArrowCursor
      onPositionChanged: function(mouse) {
        if (modelGate.moved(modelRow, mouse)) app.cursor = modelRow.key
      }
      onClicked: app.activate(modelRow.key)
    }
    PanelToolTip {
      visible: modelMouse.containsMouse && modelInfo.truncated
      text: modelInfo.title
      fontFamily: app.fontFamily
    }
  }

  component MetricRow: RowLayout {
    id: metricRow
    property string label: ""
    property string value: ""
    property bool showMeter: false
    property real meterValue: -1
    width: parent.width
    spacing: Style.space(10)

    Text {
      text: metricRow.label
      Layout.preferredWidth: metricRow.showMeter ? Style.space(52) : implicitWidth
      color: app.muted
      font.family: app.fontFamily
      font.pixelSize: Style.font.body
    }

    Rectangle {
      id: meterTrack
      visible: metricRow.showMeter
      Layout.fillWidth: true
      Layout.alignment: Qt.AlignVCenter
      implicitHeight: Math.max(Style.space(4), Math.round(Style.spacing.controlHeight * 0.14))
      radius: height / 2
      color: Style.selectedFillFor(app.foreground, Commons.Color.accent)

      Rectangle {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        height: parent.height
        radius: parent.radius
        width: parent.width * (isFinite(metricRow.meterValue) ? Math.max(0, Math.min(1, metricRow.meterValue)) : 0)
        color: app.foreground
        Behavior on width {
          NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
        }
      }
    }

    Text {
      Layout.fillWidth: !metricRow.showMeter
      Layout.minimumWidth: metricRow.showMeter ? Style.space(36) : 0
      horizontalAlignment: Text.AlignRight
      text: metricRow.value
      color: app.foreground
      font.family: app.fontFamily
      font.pixelSize: Style.font.body
    }
  }

  component NativeButton: Ui.Button {
    required property string action
    foreground: app.foreground
    fontFamily: app.fontFamily
    bordered: true
    opacity: enabled ? 1 : 0.45
    hasCursor: app.cursor === action
    onHovered: function(on) { if (on) app.cursor = action }
    onClicked: app.activate(action)
  }

  component EndpointRow: CursorSurface {
    id: endpointRow
    property string label: ""
    property string value: ""
    property string endpoint: "local"
    property string glyph: ""
    width: parent.width
    implicitHeight: endpointColumn.implicitHeight + Style.space(18)
    foreground: app.foreground
    hasCursor: app.cursor === endpoint
    opacity: value !== "" ? 1 : 0.45

    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(10)
      spacing: Style.space(10)
      Text { text: endpointRow.glyph; color: app.muted; font.family: app.fontFamily; font.pixelSize: Style.font.heading }
      Column {
        id: endpointColumn
        Layout.fillWidth: true
        spacing: Style.space(1)
        Text { width: parent.width; text: endpointRow.label; color: app.foreground; font.family: app.fontFamily; font.pixelSize: Style.font.body; elide: Text.ElideRight }
        Text { width: parent.width; text: endpointRow.value || "Not connected"; color: app.muted; font.family: app.fontFamily; font.pixelSize: Style.font.caption; elide: Text.ElideMiddle }
      }
      Text { text: "󰆏"; color: app.foreground; font.family: app.fontFamily; font.pixelSize: Style.font.icon }
    }
    MouseArea {
      id: endpointMouse
      anchors.fill: parent
      hoverEnabled: true
      enabled: endpointRow.value !== "" && !app.busy
      cursorShape: Qt.PointingHandCursor
      onEntered: app.cursor = endpointRow.endpoint
      onClicked: app.activate(endpointRow.endpoint)
    }
    PanelToolTip { visible: endpointMouse.containsMouse; text: "Copy " + endpointRow.label.toLowerCase() + " URL"; fontFamily: app.fontFamily }
  }
}
