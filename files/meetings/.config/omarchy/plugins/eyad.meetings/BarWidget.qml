import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "lib/Meetings.js" as Meetings

// Bar pill and popup for the meeting recorder (omarchy-meetings), in the same
// design as the Meetings app: a title and Record when idle; a red card with the
// clock, levels, latest caption, pause/stop and notes while recording; then the
// meeting being transcribed and a "Ready" card; recent meetings with a strip of
// who spoke when. Colours come from the Omarchy theme.
//
// Left click: popup. Middle click: stop. Right click: start right away with
// the Akiflow meeting title (or "Meeting HH:MM"), or stop.
BarWidget {
  id: root
  moduleName: "eyad.meetings"

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  readonly property var service: bar && bar.shell ? bar.shell.serviceFor(moduleName) : null
  readonly property var info: service ? service.info : ({ text: "", tooltip: "Meetings", active: false, state: "idle", icon: Meetings.barIcon("idle") })
  readonly property bool recording: !!service && service.active
  readonly property bool paused: info.state === "paused"

  // "Transcribing 120/387" once the pieces are counted.
  readonly property var progress: service && service.processing && service.processing.total > 0 ? service.processing : null
  readonly property string transcribingText: progress
    ? strings.t("bar.transcribingProgress").arg(Commons.I18n.formatNumber(progress.done)).arg(Commons.I18n.formatNumber(progress.total))
    : strings.t("bar.transcribing")

  // While recording the pill is the compact view: clock and one level glyph for
  // each side (your microphone, then the computer audio).
  readonly property string barText: {
    if (vertical || info.state === "idle") return info.icon
    if (info.state === "processing") return info.icon + "  " + root.transcribingText
    var lv = service ? service.levels : { mic: 0, system: 0 }
    var waves = info.state === "recording" ? "  " + Meetings.levelGlyph(lv.mic) + Meetings.levelGlyph(lv.system) : ""
    return info.icon + "  " + info.text + waves
  }

  property bool popupOpen: false
  readonly property bool opened: popupOpen
  function open() { popupOpen = true }
  function close() { popupOpen = false }
  // Notes still waiting for their save timer go to the recorder before it stops.
  function stopRecording() {
    if (!root.service) return
    if (notesSave.running) { notesSave.stop(); root.service.saveNotes(notesEdit.text) }
    root.service.stop()
  }
  function toggle() { if (popupOpen) close(); else open() }

  property string suggestion: ""
  property string confirmDeleteId: ""
  readonly property var library: Meetings.filterMeetings(service ? service.recent : [], librarySearch.text)

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property color fg: bar ? bar.foreground : Commons.Color.foreground
  readonly property color dim: Qt.darker(fg, 1.45)
  readonly property color faint: Qt.darker(fg, 1.9)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  // Theme colours shared with the web app: you (accent), the call (blue), speakers.
  readonly property var tc: service && service.themeColors ? service.themeColors : Meetings.parsePalette("")
  readonly property color micColor: Commons.Color.accent
  readonly property color callColor: tc.call
  readonly property color amber: tc.amber
  readonly property real gap: Style.space(8)

  function startFromField() {
    if (!service) return
    service.start(titleField.text)
    close()
  }

  onPopupOpenChanged: {
    confirmDeleteId = ""
    if (!service) return
    if (popupOpen) {
      service.popupOpened()
      if (!recording) {
        suggestion = service.suggestedTitle()
        titleField.text = suggestion
        titleField.selectAll()
      }
    } else {
      service.popupClosed()
    }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.barText
    active: root.info.active
    horizontalMargin: 8.75
    verticalPadding: 8.75
    tooltipText: root.info.tooltip
    onPressed: function(b) {
      if (!root.service) return
      if (b === Qt.MiddleButton) root.stopRecording()
      else if (b === Qt.RightButton) root.service.toggle("")
      else root.toggle()
    }
  }

  // A level meter: a rounded track and a bar in the source's colour.
  component Meter: Item {
    id: meter
    property string label: ""
    property color tone: root.fg
    property real level: 0
    width: parent ? parent.width : 0
    height: Math.max(meterLabel.implicitHeight, Style.space(8))
    Text {
      id: meterLabel
      textFormat: Text.PlainText
      width: Style.space(112)
      anchors.verticalCenter: parent.verticalCenter
      text: meter.label
      color: meter.tone
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }
    Rectangle {
      anchors.left: meterLabel.right
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      height: Style.space(6)
      radius: height / 2
      color: Util.alpha(root.fg, 0.08)
      Rectangle {
        height: parent.height
        radius: parent.radius
        color: meter.tone
        width: parent.width * Math.min(1, meter.level * 1.6)
        Behavior on width { NumberAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic } }
      }
    }
  }

  // A tinted card: red while recording, the accent when ready, neutral otherwise.
  component Card: Rectangle {
    property color tone: root.fg
    property real strength: 0.06
    width: parent ? parent.width : 0
    radius: Math.max(Style.cornerRadius, Style.space(8))
    color: Util.alpha(tone, strength)
    border.color: Util.alpha(tone, strength * 3)
    border.width: 1
  }

  KeyboardPanel {
    id: popup
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.popupOpen
    focusTarget: root.recording ? keys : titleField
    contentWidth: popup.fittedContentWidth(Style.space(440))
    contentHeight: popup.fittedContentHeight(column.implicitHeight, Style.space(680))

    PanelKeyCatcher {
      id: keys
      anchors.fill: parent
      onCloseRequested: root.close()
      onTextKey: function(t) {
        if (!root.service) return
        if (t === " " || t === "p") root.service.togglePause()
        else if (t === "s") { root.stopRecording(); root.close() }
      }
      onActivateRequested: if (root.service && root.recording) root.service.togglePause()

      Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
          id: column
          width: flick.width
          spacing: Style.space(10)

          // ---- Header: name and the way into the app
          Item {
            width: parent.width
            height: Math.max(headerTitle.implicitHeight, appButton.height)

            Text {
              id: headerTitle
              textFormat: Text.PlainText
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              text: strings.t("header.title")
              color: root.fg
              font.family: root.fontFamily
              font.pixelSize: Style.font.title
              font.bold: true
            }
            Row {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(4)
              PanelActionButton {
                anchors.verticalCenter: parent.verticalCenter
                iconText: ""
                tooltipText: strings.t("header.openFolder")
                foreground: root.dim
                fontSize: Style.font.bodySmall
                onClicked: { root.service.openFolder(); root.close() }
              }
              Button {
                id: appButton
                text: strings.t("header.openApp")
                foreground: root.fg
                accent: Commons.Color.accent
                tooltipText: strings.t("header.openAppTooltip")
                onClicked: { root.service.openApp(); root.close() }
              }
            }
          }

          // ---- New recording
          Column {
            visible: !root.recording
            width: parent.width
            spacing: Style.space(6)

            TextField {
              id: titleField
              width: parent.width
              placeholderText: Meetings.defaultTitle(root.service ? root.service.nowMs : Date.now())
              foreground: root.fg
              font.family: root.fontFamily
              Keys.onPressed: function(event) {
                if (event.key === Qt.Key_Escape) { root.close(); event.accepted = true }
                else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { root.startFromField(); event.accepted = true }
              }
            }
            Text {
              textFormat: Text.PlainText
              width: parent.width
              visible: root.suggestion !== ""
              text: titleField.text === root.suggestion ? strings.t("new.fromCalendar") : strings.t("new.calendarSuggestion").arg(root.suggestion)
              color: root.faint
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
              MouseArea {
                anchors.fill: parent
                enabled: titleField.text !== root.suggestion
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: { titleField.text = root.suggestion; titleField.forceActiveFocus() }
              }
            }
            Column {
              width: parent.width
              spacing: Style.space(4)
              topPadding: Style.space(2)
              bottomPadding: Style.space(2)
              Meter { label: strings.t("new.microphone"); tone: root.micColor; level: root.service ? root.service.levels.mic : 0 }
              Meter { label: strings.t("new.computerAudio"); tone: root.callColor; level: root.service ? root.service.levels.system : 0 }
            }
            Button {
              text: strings.t("new.record")
              iconText: ""
              foreground: Commons.Color.urgent
              accent: Commons.Color.urgent
              bordered: true
              tooltipText: strings.t("new.recordTooltip")
              onClicked: root.startFromField()
            }
          }

          // ---- Recording in progress
          Card {
            visible: root.recording
            tone: root.paused ? root.amber : Commons.Color.urgent
            strength: root.paused ? 0.07 : 0.11
            height: visible ? liveCol.implicitHeight + Style.space(20) : 0

            Column {
              id: liveCol
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: parent.top
              anchors.margins: Style.space(10)
              spacing: Style.space(8)

              Item {
                width: parent.width
                height: Math.max(liveTitle.implicitHeight, liveClock.implicitHeight)
                Rectangle {
                  id: liveDot
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                  width: Style.space(9)
                  height: width
                  radius: width / 2
                  color: root.paused ? root.amber : Commons.Color.urgent
                  SequentialAnimation on opacity {
                    // A slow breath while recording; still when animations are off.
                    running: root.popupOpen && root.info.state === "recording" && Style.duration(700) > 0
                    loops: Animation.Infinite
                    NumberAnimation { to: 0.25; duration: Style.duration(700); easing.type: Easing.OutCubic }
                    NumberAnimation { to: 1; duration: Style.duration(700); easing.type: Easing.OutCubic }
                    onRunningChanged: if (!running) liveDot.opacity = 1
                  }
                }
                Text {
                  id: liveTitle
                  textFormat: Text.PlainText
                  anchors.left: liveDot.right
                  anchors.leftMargin: Style.space(8)
                  anchors.right: liveClock.left
                  anchors.rightMargin: Style.space(8)
                  anchors.verticalCenter: parent.verticalCenter
                  text: root.service && root.service.current ? root.service.current.title : ""
                  color: root.fg
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.subtitle
                  font.bold: true
                  elide: Text.ElideRight
                }
                Text {
                  id: liveClock
                  textFormat: Text.PlainText
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  text: (root.paused ? "  " : "") + root.info.text
                  color: root.paused ? root.amber : root.fg
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.title
                  font.features: { "tnum": 1 }
                }
              }

              Meter { label: strings.t("live.you"); tone: root.micColor; level: root.service ? root.service.levels.mic : 0 }
              Meter { label: strings.t("live.callAudio"); tone: root.callColor; level: root.service ? root.service.levels.system : 0 }

              // The latest caption the recorder heard.
              Rectangle {
                width: parent.width
                visible: !!root.service && root.service.liveLines.length > 0
                height: visible ? captionText.implicitHeight + Style.space(14) : 0
                radius: Math.max(Style.cornerRadius, Style.space(6))
                color: Util.alpha(Commons.Color.background, 0.55)
                Text {
                  id: captionText
                  textFormat: Text.PlainText
                  anchors.fill: parent
                  anchors.margins: Style.space(7)
                  readonly property var line: root.service && root.service.liveLines.length ? root.service.liveLines[root.service.liveLines.length - 1] : null
                  text: line ? strings.t(line.source === "system" ? "live.captionCall" : "live.captionYou").arg(line.text) : ""
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  wrapMode: Text.WordWrap
                  maximumLineCount: 2
                  elide: Text.ElideRight
                  horizontalAlignment: Text.AlignLeft
                }
              }

              Row {
                spacing: Style.space(6)
                Button {
                  text: root.paused ? strings.t("live.resume") : strings.t("live.pause")
                  iconText: root.paused ? "" : ""
                  foreground: root.fg
                  tooltipText: "Space"
                  onClicked: root.service.togglePause()
                }
                Button {
                  text: strings.t("live.stop")
                  iconText: ""
                  foreground: Commons.Color.urgent
                  accent: Commons.Color.urgent
                  bordered: true
                  tooltipText: "s"
                  onClicked: { root.stopRecording(); root.close() }
                }
                Button {
                  text: strings.t("live.openLive")
                  foreground: root.fg
                  tooltipText: strings.t("live.openLiveTooltip")
                  onClicked: { root.service.openLive(); root.close() }
                }
              }

              // Notes beside the recording: saved as you type, each paragraph timestamped.
              Rectangle {
                width: parent.width
                height: Math.max(Style.space(56), notesEdit.contentHeight + Style.space(14))
                radius: Math.max(Style.cornerRadius, Style.space(6))
                color: Util.alpha(Commons.Color.background, 0.55)
                border.color: notesEdit.activeFocus ? Util.alpha(Commons.Color.accent, 0.6) : Util.alpha(root.fg, 0.12)
                border.width: 1
                TextEdit {
                  id: notesEdit
                  anchors.fill: parent
                  anchors.margins: Style.space(7)
                  text: root.service ? root.service.notesText : ""
                  Connections {
                    target: root.service
                    function onNotesTextChanged() {
                      if (!notesEdit.activeFocus && notesEdit.text !== root.service.notesText) notesEdit.text = root.service.notesText
                    }
                  }
                  color: root.fg
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.body
                  wrapMode: TextEdit.Wrap
                  selectByMouse: true
                  onTextChanged: if (activeFocus) notesSave.restart()
                  Keys.onEscapePressed: root.close()
                  Text {
                    textFormat: Text.PlainText
                    visible: !notesEdit.text && !notesEdit.activeFocus
                    text: strings.t("live.notesPlaceholder")
                    color: root.faint
                    font: notesEdit.font
                  }
                }
                Timer {
                  id: notesSave
                  interval: 1200
                  onTriggered: if (root.service) root.service.saveNotes(notesEdit.text)
                }
              }
            }
          }

          // ---- Just stopped: being transcribed
          Card {
            visible: !root.recording && !!root.service && !!root.service.processing
            height: visible ? procCol.implicitHeight + Style.space(20) : 0

            Column {
              id: procCol
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: parent.top
              anchors.margins: Style.space(10)
              spacing: Style.space(6)

              Text {
                textFormat: Text.PlainText
                width: parent.width
                text: root.service && root.service.processing ? root.service.processing.title : ""
                color: root.fg
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                font.bold: true
                elide: Text.ElideRight
              }
              Rectangle {
                id: procTrack
                width: parent.width
                height: Style.space(5)
                radius: height / 2
                color: Util.alpha(root.fg, 0.08)
                clip: true
                Rectangle {
                  id: procFill
                  // The share of pieces transcribed; a sweep until they are counted.
                  width: root.progress ? parent.width * Math.min(1, root.progress.done / root.progress.total) : parent.width * 0.3
                  height: parent.height
                  radius: parent.radius
                  color: Commons.Color.accent
                  Behavior on width { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
                  Binding { target: procFill; property: "x"; value: 0; when: !!root.progress }
                  NumberAnimation on x {
                    // Constant motion, so linear; with animations off the bar rests.
                    running: !root.progress && root.popupOpen && procTrack.visible && Style.duration(1400) > 0
                    from: -procTrack.width * 0.3
                    to: procTrack.width
                    duration: Style.duration(1400)
                    loops: Animation.Infinite
                  }
                }
              }
              Text {
                textFormat: Text.PlainText
                width: parent.width
                text: root.progress
                  ? strings.t("processing.progress").arg(Commons.I18n.formatNumber(root.progress.done)).arg(Commons.I18n.formatNumber(root.progress.total))
                  : strings.t("processing.body")
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                wrapMode: Text.WordWrap
              }
            }
          }

          // ---- Ready: the meeting that just finished
          Card {
            id: ready
            readonly property var meeting: root.service ? root.service.justFinished : null
            visible: !root.recording && !!meeting
            tone: Commons.Color.accent
            strength: 0.10
            height: visible ? readyCol.implicitHeight + Style.space(20) : 0

            Column {
              id: readyCol
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: parent.top
              anchors.margins: Style.space(10)
              spacing: Style.space(6)

              Item {
                width: parent.width
                height: readyTitle.implicitHeight
                Text {
                  id: readyTitle
                  textFormat: Text.PlainText
                  anchors.left: parent.left
                  anchors.right: dismiss.left
                  anchors.rightMargin: Style.space(8)
                  text: ready.meeting ? ready.meeting.title : ""
                  color: root.fg
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.body
                  font.bold: true
                  elide: Text.ElideRight
                }
                PanelActionButton {
                  id: dismiss
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  iconText: ""
                  tooltipText: strings.t("ready.dismiss")
                  foreground: root.dim
                  fontSize: Style.font.caption
                  onClicked: root.service.dismissFinished()
                }
              }
              Text {
                textFormat: Text.PlainText
                width: parent.width
                text: {
                  var m = ready.meeting
                  if (!m) return ""
                  var parts = [strings.t("ready.ready"), Meetings.fmtDuration(m.durationSecs), Meetings.fmtWords(m.words)]
                  if (m.speakers && m.speakers.length) parts.push(strings.tn("ready.speakers", m.speakers.length).arg(Commons.I18n.formatNumber(m.speakers.length)))
                  if (m.unnamed) parts.push(strings.tn("ready.unnamed", m.unnamed).arg(Commons.I18n.formatNumber(m.unnamed)))
                  return parts.join(" · ")
                }
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                wrapMode: Text.WordWrap
              }
              Row {
                spacing: Style.space(6)
                Button {
                  text: strings.t("ready.open")
                  foreground: root.fg
                  accent: Commons.Color.accent
                  selected: true
                  onClicked: { root.service.openViewer(ready.meeting.id); root.service.dismissFinished(); root.close() }
                }
                Button {
                  text: ready.meeting && ready.meeting.hasSummary ? strings.t("ready.summary") : strings.t("ready.summarize")
                  foreground: root.fg
                  onClicked: root.service.openSummary(ready.meeting)
                }
                Button {
                  text: strings.t("ready.copy")
                  foreground: root.fg
                  onClicked: root.service.copyTranscript(ready.meeting)
                }
              }
            }
          }

          // ---- Audio problems
          Repeater {
            model: root.service ? root.service.issues : []
            delegate: Card {
              id: issue
              required property var modelData
              width: column.width
              tone: modelData.severity === "error" ? Commons.Color.urgent : root.amber
              strength: 0.10
              height: issueRow.implicitHeight + Style.space(14)

              Item {
                id: issueRow
                anchors.fill: parent
                anchors.margins: Style.space(7)
                implicitHeight: Math.max(issueText.implicitHeight, issueButton.visible ? issueButton.height : 0)

                Text {
                  id: issueText
                  textFormat: Text.PlainText
                  anchors.left: parent.left
                  anchors.right: issueButton.visible ? issueButton.left : parent.right
                  anchors.rightMargin: Style.space(8)
                  anchors.verticalCenter: parent.verticalCenter
                  text: (issue.modelData.severity === "error" ? "  " : "  ") + issue.modelData.text
                  color: root.fg
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  wrapMode: Text.WordWrap
                }
                Button {
                  id: issueButton
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  visible: issue.modelData.action !== ""
                  text: issue.modelData.actionText
                  foreground: root.fg
                  onClicked: root.service.fixAudio(issue.modelData.action)
                }
              }
            }
          }

          Text {
            textFormat: Text.PlainText
            visible: !!root.service && root.service.lastError !== "" && !root.recording
            width: parent.width
            text: root.service ? root.service.lastError : ""
            color: Commons.Color.urgent
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }

          Text {
            textFormat: Text.PlainText
            visible: !root.service
            width: parent.width
            text: strings.t("service.missing")
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
          }

          // ---- Audio sources, when nothing is wrong
          Text {
            textFormat: Text.PlainText
            visible: !!root.service && !!root.service.audio && root.service.issues.length === 0 && !!root.service.audio.mic
            width: parent.width
            text: {
              var a = root.service ? root.service.audio : null
              if (!a || !a.mic) return ""
              return "  " + Meetings.shortDevice(a.mic.description) + "      " + (a.output ? Meetings.shortDevice(a.output.description) : strings.t("audio.defaultOutput"))
            }
            color: root.faint
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
          }

          PanelSeparator { width: parent.width; foreground: root.fg }

          // ---- Recent meetings, including existing audio/video imports
          Item {
            width: parent.width
            height: recentLabel.implicitHeight
            Text {
              id: recentLabel
              textFormat: Text.PlainText
              anchors.left: parent.left
              text: strings.t("recent.title")
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
              font.letterSpacing: 0.8
            }
            Text {
              textFormat: Text.PlainText
              anchors.right: parent.right
              readonly property int count: root.service ? root.service.recent.length : 0
              text: strings.tn("recent.count", count).arg(Commons.I18n.formatNumber(count))
              color: root.faint
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
          }

          TextField {
            id: librarySearch
            width: parent.width
            placeholderText: strings.t("recent.search")
            foreground: root.fg
            font.family: root.fontFamily
            Keys.onPressed: function(event) {
              if (event.key === Qt.Key_Escape) { root.close(); event.accepted = true }
              else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                if (root.library.length === 1) { root.service.openViewer(root.library[0].id); root.close() }
                event.accepted = true
              }
            }
          }

          Text {
            textFormat: Text.PlainText
            visible: !!root.service && root.library.length === 0
            width: parent.width
            text: librarySearch.text.trim() ? strings.t("recent.noMatch") : strings.t("recent.empty")
            wrapMode: Text.WordWrap
            color: root.faint
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          Repeater {
            model: root.library

            delegate: Item {
              id: row
              required property var modelData
              readonly property bool live: !!root.service && root.service.meetingId === modelData.id
              readonly property bool transcribing: !live && (modelData.status === "running" || (!!root.service.processing && root.service.processing.id === modelData.id))
              readonly property bool hasSpeech: modelData.transcribed && modelData.words > 0
              readonly property bool summarizing: !!root.service && root.service.summarizingId === modelData.id
              readonly property bool confirming: root.confirmDeleteId === modelData.id

              width: column.width
              height: rowCol.implicitHeight + Style.space(14)

              Rectangle {
                anchors.fill: parent
                radius: Math.max(Style.cornerRadius, Style.space(6))
                color: Style.hoverFill
                visible: rowMouse.containsMouse
              }

              MouseArea {
                id: rowMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  if (row.live) root.service.openLive()
                  else root.service.openViewer(row.modelData.id)
                  root.close()
                }
              }

              Column {
                id: rowCol
                anchors.left: parent.left
                anchors.leftMargin: Style.space(8)
                anchors.right: actions.left
                anchors.rightMargin: Style.space(6)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(3)

                Text {
                  textFormat: Text.PlainText
                  width: parent.width
                  text: row.modelData.title
                  color: root.fg
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.body
                  horizontalAlignment: Text.AlignLeft
                  elide: Text.ElideRight
                }
                Text {
                  textFormat: Text.PlainText
                  width: parent.width
                  text: row.live ? strings.t("row.recordingNow")
                    : row.transcribing ? strings.t("row.transcribing").arg(Meetings.fmtWhen(Meetings.parseTime(row.modelData.startedAt), root.service.nowMs))
                    : row.summarizing ? strings.t("row.summarizing").arg(Meetings.meetingMeta(row.modelData, root.service.nowMs))
                    : row.modelData.review ? strings.t("row.toCheck").arg(Meetings.meetingMeta(row.modelData, root.service.nowMs)).arg(Commons.I18n.formatNumber(row.modelData.review))
                    : Meetings.meetingMeta(row.modelData, root.service.nowMs)
                  color: row.live ? Commons.Color.urgent : root.faint
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideRight
                }
                // Who spoke when, as in the app's list.
                Rectangle {
                  id: strip
                  visible: !row.live && !row.transcribing && !!row.modelData.lanes && row.modelData.lanes.length > 0
                  width: parent.width
                  height: visible ? Style.space(5) : 0
                  radius: 2
                  color: Util.alpha(root.fg, 0.06)
                  Repeater {
                    model: strip.visible ? Meetings.laneSpans(row.modelData.lanes, row.modelData.durationSecs, 60) : []
                    delegate: Rectangle {
                      required property var modelData
                      x: strip.width * modelData.x
                      width: Math.max(2, strip.width * modelData.w)
                      height: strip.height
                      radius: 1
                      color: root.tc.speakers[modelData.speaker % 8]
                    }
                  }
                }
              }

              Row {
                id: actions
                anchors.right: parent.right
                anchors.rightMargin: Style.space(2)
                anchors.verticalCenter: parent.verticalCenter
                spacing: 0
                visible: !row.live && !row.transcribing

                PanelActionButton {
                  visible: row.hasSpeech
                  iconText: row.summarizing ? "" : (row.modelData.hasSummary ? "" : "")
                  tooltipText: row.summarizing ? strings.t("row.summarizingTooltip") : row.modelData.hasSummary ? strings.t("row.openSummary") : strings.t("row.summarizeWithClaude")
                  foreground: row.modelData.hasSummary ? Commons.Color.accent : root.dim
                  fontSize: Style.font.bodySmall
                  onClicked: {
                    if (row.summarizing) return
                    root.service.openSummary(row.modelData)
                    if (row.modelData.hasSummary) root.close()
                  }
                }
                PanelActionButton {
                  visible: row.hasSpeech
                  iconText: ""
                  tooltipText: strings.t("row.copyTranscript")
                  foreground: root.dim
                  fontSize: Style.font.bodySmall
                  onClicked: root.service.copyTranscript(row.modelData)
                }
                PanelActionButton {
                  iconText: ""
                  tooltipText: row.confirming ? strings.t("row.deleteConfirm") : strings.t("row.delete")
                  foreground: row.confirming ? Commons.Color.urgent : root.faint
                  fontSize: Style.font.bodySmall
                  onClicked: {
                    if (row.confirming) {
                      root.confirmDeleteId = ""
                      root.service.deleteMeeting(row.modelData)
                    } else {
                      root.confirmDeleteId = row.modelData.id
                      confirmReset.restart()
                    }
                  }
                }
              }
            }
          }

          Text {
            textFormat: Text.PlainText
            width: parent.width
            text: root.recording ? strings.t("hint.recording") : strings.t("hint.idle")
            color: root.faint
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }
        }
      }
    }
  }

  Timer {
    id: confirmReset
    interval: 4000
    onTriggered: root.confirmDeleteId = ""
  }
}
