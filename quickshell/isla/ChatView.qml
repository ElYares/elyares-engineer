// El chat de la sesión a la vista: lo último que se dijo y una línea para escribir.
// El daemon manda las entradas ya recortadas; aquí solo se dibujan y se manda lo escrito.
import QtQuick

Item {
    id: root
    property var chat: ({})                 // snap.panels.chat: { busy, asking, model, entries: [{kind, text}] }
    property color fg: "#c2c7cf"
    property color accent: "#cbb693"
    property color bg: "#161a20"
    signal send(string text)
    signal stop()

    readonly property bool typing: input.activeFocus      // la isla no se cierra mientras escribes
    readonly property var entries: chat && chat.entries ? chat.entries : []

    Text {
        visible: !root.entries.length
        color: root.fg; opacity: 0.6; font.pixelSize: 13
        text: "Escribe abajo para hablar con Claude en esta sesión"
    }

    ListView {
        id: list
        anchors { left: parent.left; right: parent.right; top: parent.top; bottom: field.top; bottomMargin: 8 }
        clip: true; spacing: 6
        model: root.entries
        onCountChanged: positionViewAtEnd()
        onContentHeightChanged: if (!moving) positionViewAtEnd()
        delegate: Rectangle {
            readonly property bool mine: modelData.kind === "you" || modelData.kind === "flow"
            readonly property bool bad: modelData.kind === "error"
            width: bubble.width + 20; height: bubble.height + 12; radius: 10
            x: mine ? list.width - width : 0
            color: bad ? Qt.rgba(1, 0.3, 0.37, 0.18) : mine ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.22) : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.07)
            Text {
                id: bubble
                x: 10; y: 6
                width: Math.min(list.width - 60, implicitWidth)
                wrapMode: Text.Wrap; textFormat: Text.PlainText
                color: root.fg; font.pixelSize: 12
                opacity: modelData.kind === "foot" || modelData.kind === "note" ? 0.55 : 1
                text: modelData.text
            }
        }
    }

    Rectangle {
        id: field
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: 30; radius: 15; color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.10)
        border.width: input.activeFocus ? 1 : 0; border.color: root.accent
        TextInput {
            id: input
            anchors { left: parent.left; right: stopBtn.left; verticalCenter: parent.verticalCenter; leftMargin: 14; rightMargin: 8 }
            color: root.fg; font.pixelSize: 13; clip: true; selectByMouse: true
            onAccepted: { if (text.trim()) { root.send(text); text = "" } }
            Text { visible: !input.text; text: root.chat.busy ? "Claude está trabajando…" : "Escribe y pulsa Enter"; color: root.fg; opacity: 0.45; font.pixelSize: 13 }
        }
        Rectangle {                                          // cortar el turno en curso
            id: stopBtn
            visible: !!root.chat.busy
            anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
            width: 52; height: 20; radius: 10; color: "#ff4d5e"
            Text { anchors.centerIn: parent; text: "Parar"; color: "white"; font.pixelSize: 11; font.bold: true }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.stop() }
        }
    }

    onVisibleChanged: if (visible) input.forceActiveFocus()
    function focusInput() { input.forceActiveFocus() }
}
